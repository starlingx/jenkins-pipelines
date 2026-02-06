#!/usr/bin/env python3
"""
Discover latest base Docker image and update build.conf

Resolves 'latest' tags to timestamp-specific tags for traceability.
Supports Harbor API and Docker Hub authentication.

Usage: Called automatically from configure-build.sh
"""

import requests
import urllib3
import re
import sys
import os
import json
from datetime import datetime, timezone

urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)


def parse_docker_image(image_ref):
    """
    Parse Docker image reference into components.

    Returns: (registry, namespace, image_name, tag) or None if cannot parse

    Examples:
        admin-2.cumulus.wrs.com:30093/wind-river/stx-debian:WRCP_24.09_PRESTAGING-bullseye-amd64-stable-latest
        -> ('admin-2.cumulus.wrs.com:30093', 'wind-river', 'stx-debian', 'WRCP_24.09_PRESTAGING-bullseye-amd64-stable-latest')

        starlingxio/stx-debian:master-bullseye-amd64-stable-latest
        -> ('docker.io', 'starlingxio', 'stx-debian', 'master-bullseye-amd64-stable-latest')
    """
    # Remove quotes if present
    image_ref = image_ref.strip().strip('"').strip("'")

    if not image_ref:
        return None

    # Split tag
    if ':' in image_ref:
        image_path, tag = image_ref.rsplit(':', 1)
    else:
        image_path = image_ref
        tag = 'latest'

    # Split registry/namespace/image
    parts = image_path.split('/')

    if len(parts) == 1:
        # image_name only (e.g., 'ubuntu')
        return ('docker.io', 'library', parts[0], tag)
    elif len(parts) == 2:
        # namespace/image (e.g., 'starlingxio/stx-debian')
        return ('docker.io', parts[0], parts[1], tag)
    elif len(parts) >= 3:
        # registry/namespace/image or registry/project/namespace/image
        registry = parts[0]
        # For Harbor-style multi-level paths, join all middle parts as namespace
        namespace = '/'.join(parts[1:-1])
        image_name = parts[-1]
        return (registry, namespace, image_name, tag)

    return None


def find_docker_config():
    """
    Find docker config.json in multiple locations.

    Search order:
    1. /var/lib/jenkins/.docker-jenkins-official/config.json (Jenkins official)
    2. $DOCKER_CONFIG/config.json (environment variable)
    3. ~/.docker/config.json (user default)

    Returns: Path to config.json or None if not found
    """
    locations = [
        '/var/lib/jenkins/.docker-jenkins-official/config.json',
    ]

    # Add DOCKER_CONFIG path if set
    docker_config_env = os.environ.get('DOCKER_CONFIG')
    if docker_config_env:
        locations.append(os.path.join(docker_config_env, 'config.json'))

    # Add user home default
    locations.append(os.path.expanduser('~/.docker/config.json'))

    for path in locations:
        if path and os.path.exists(path):
            print(f"Found Docker config at: {path}", file=sys.stderr)
            return path

    print("No Docker config found in standard locations", file=sys.stderr)
    return None


def load_docker_credentials(config_path):
    """
    Load Docker Hub credentials from config.json.

    Returns: (username, password) tuple or (None, None) if not found
    """
    try:
        with open(config_path, 'r') as f:
            config = json.load(f)
            auths = config.get('auths', {})

            # Check for docker.io or index.docker.io credentials
            for registry_url in ['https://index.docker.io/v1/', 'docker.io', 'index.docker.io']:
                if registry_url in auths:
                    auth_entry = auths[registry_url]
                    if 'auth' in auth_entry:
                        # Decode base64 credential
                        import base64
                        decoded = base64.b64decode(auth_entry['auth']).decode('utf-8')
                        username, password = decoded.split(':', 1)
                        print(f"Found Docker Hub credentials in {config_path}", file=sys.stderr)
                        return (username, password)

    except Exception as e:
        print(f"Warning: Could not load credentials from {config_path}: {e}", file=sys.stderr)

    return (None, None)


def get_authenticated_token(username, password, namespace, image_name):
    """Get Docker Hub token using username/password authentication"""
    token_url = f'https://auth.docker.io/token?service=registry.docker.io&scope=repository:{namespace}/{image_name}:pull'

    try:
        resp = requests.get(token_url, auth=(username, password), timeout=30)
        if resp.status_code == 200:
            token = resp.json().get('token')
            if token:
                print("Successfully authenticated with Docker Hub", file=sys.stderr)
                return token
        else:
            print(f"Warning: Docker Hub auth returned {resp.status_code}", file=sys.stderr)
    except Exception as e:
        print(f"Warning: Docker Hub authentication failed: {e}", file=sys.stderr)

    return None


def get_anonymous_token(namespace, image_name):
    """Get Docker Hub token using anonymous access"""
    token_url = f'https://auth.docker.io/token?service=registry.docker.io&scope=repository:{namespace}/{image_name}:pull'

    try:
        resp = requests.get(token_url, timeout=30)
        if resp.status_code == 200:
            token = resp.json().get('token')
            if token:
                print("Using anonymous Docker Hub access", file=sys.stderr)
                return token
    except Exception as e:
        print(f"Warning: Could not get anonymous token: {e}", file=sys.stderr)

    return None


def get_dockerhub_token(namespace, image_name):
    """
    Get Docker Hub authentication token.

    Tries multiple methods in order:
    1. Authenticated token using credentials from docker config
    2. Anonymous token (fallback for public images)

    Note: Does NOT run docker login to avoid interfering with host-docker-login.sh
          which runs later in the PREPARE stage.

    Returns: Token string or None
    """
    # Try using existing credentials from config
    config_path = find_docker_config()
    if config_path:
        username, password = load_docker_credentials(config_path)
        if username and password:
            token = get_authenticated_token(username, password, namespace, image_name)
            if token:
                return token
            print("Authenticated token failed, falling back to anonymous", file=sys.stderr)

    # Fallback to anonymous token
    return get_anonymous_token(namespace, image_name)


def resolve_tag_harbor(registry, namespace, image_name, latest_tag):
    """Query Harbor API and resolve latest tag to timestamp tag"""
    harbor_url = f"https://{registry}"
    url = f"{harbor_url}/api/v2.0/projects/{namespace}/repositories/{image_name}/artifacts"
    params = {'page': 1, 'page_size': 100, 'with_tag': 'true'}

    try:
        resp = requests.get(url, params=params, verify=False, timeout=30)
        if resp.status_code != 200:
            print(f"ERROR: Harbor API returned {resp.status_code}", file=sys.stderr)
            return None
        artifacts = resp.json()
    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return None

    # Find artifact with latest tag
    for artifact in artifacts:
        if 'tags' not in artifact:
            continue
        for tag_obj in artifact['tags']:
            if tag_obj.get('name') == latest_tag:
                # Find timestamp tag on same artifact
                # Support both formats:
                # - Harbor: YYYY-MM-DD_HH-MM-SS
                # - Docker Hub: YYYYMMDDTHHMMSSZ
                for t in artifact['tags']:
                    tag_name = t.get('name', '')
                    if re.search(r'(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}|\d{8}T\d{6}Z)$', tag_name):
                        return tag_name

    return None


def resolve_tag_dockerhub(namespace, image_name, latest_tag):
    """Query Docker Hub API and resolve latest tag to timestamp tag"""

    # Get authentication token
    token = get_dockerhub_token(namespace, image_name)

    headers = {}
    if token:
        headers['Authorization'] = f'Bearer {token}'

    # Get manifest for latest tag to find digest
    manifest_url = f'https://registry-1.docker.io/v2/{namespace}/{image_name}/manifests/{latest_tag}'
    headers['Accept'] = 'application/vnd.docker.distribution.manifest.v2+json'

    try:
        resp = requests.get(manifest_url, headers=headers, timeout=30)

        # Handle 401 by retrying without authentication
        if resp.status_code == 401:
            print(f"ERROR: Docker Hub API returned 401 (Unauthorized)", file=sys.stderr)
            print(f"This may indicate:", file=sys.stderr)
            print(f"  - Credentials do not have access to {namespace}/{image_name}", file=sys.stderr)
            print(f"  - Image repository does not exist or is private", file=sys.stderr)
            print(f"  - Token scope is incorrect", file=sys.stderr)
            print(f"Retrying with anonymous access...", file=sys.stderr)

            # Retry without authentication for public images
            headers = {'Accept': 'application/vnd.docker.distribution.manifest.v2+json'}
            resp = requests.get(manifest_url, headers=headers, timeout=30)
            if resp.status_code != 200:
                print(f"ERROR: Anonymous access also failed: {resp.status_code}", file=sys.stderr)
                return None
            print(f"Anonymous access succeeded", file=sys.stderr)
        elif resp.status_code != 200:
            print(f"ERROR: Docker Hub API returned {resp.status_code}", file=sys.stderr)
            return None

        digest = resp.headers.get('Docker-Content-Digest')
        if not digest:
            print(f"ERROR: No digest found for {latest_tag}", file=sys.stderr)
            return None

        print(f"Found digest for {latest_tag}: {digest}", file=sys.stderr)

        # List all tags and find one with timestamp pattern matching same digest
        # Use same headers (auth or anonymous) that worked above
        tags_url = f'https://registry-1.docker.io/v2/{namespace}/{image_name}/tags/list'
        resp = requests.get(tags_url, headers=headers, timeout=30)
        if resp.status_code != 200:
            print(f"ERROR: Cannot list tags: {resp.status_code}", file=sys.stderr)
            return None

        tags = resp.json().get('tags', [])

        # Check each timestamp-pattern tag to find one with matching digest
        # Support both formats:
        # - Harbor: YYYY-MM-DD_HH-MM-SS
        # - Docker Hub: YYYYMMDDTHHMMSSZ
        timestamp_tags = [t for t in tags if re.search(r'(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}|\d{8}T\d{6}Z)', t)]
        timestamp_tags.sort(reverse=True)  # newest first

        for tag in timestamp_tags:
            tag_manifest_url = f'https://registry-1.docker.io/v2/{namespace}/{image_name}/manifests/{tag}'
            resp = requests.get(tag_manifest_url, headers=headers, timeout=30)
            if resp.status_code == 200:
                tag_digest = resp.headers.get('Docker-Content-Digest')
                if tag_digest == digest:
                    return tag

        print(f"Warning: Could not find timestamp tag matching digest {digest}", file=sys.stderr)
        return None

    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return None


def resolve_tag(registry, namespace, image_name, latest_tag):
    """Resolve tag using appropriate registry API"""
    if registry == 'docker.io':
        return resolve_tag_dockerhub(namespace, image_name, latest_tag)
    else:
        # Assume Harbor API for private registries
        return resolve_tag_harbor(registry, namespace, image_name, latest_tag)


def cleanup_metadata():
    """Remove old metadata file when discovery is skipped"""
    build_home = os.environ.get('BUILD_HOME')
    if not build_home:
        return

    metadata_file = os.path.join(build_home, 'DOCKER_IMAGE_BASE_INFO')

    if os.path.exists(metadata_file):
        os.remove(metadata_file)
        print(f"Removed stale metadata file: {metadata_file}", file=sys.stderr)


def save_metadata(registry, namespace, image_name, latest_tag, timestamp_tag):
    """Save base build metadata for traceability"""
    # Construct full image reference
    full_image = f"{registry}/{namespace}/{image_name}:{timestamp_tag}"

    # Get BUILD_HOME from environment
    build_home = os.environ.get('BUILD_HOME')
    if not build_home:
        print("ERROR: BUILD_HOME environment variable not set", file=sys.stderr)
        return None

    # Delete old metadata file if exists
    metadata_file = os.path.join(build_home, 'DOCKER_IMAGE_BASE_INFO')
    if os.path.exists(metadata_file):
        os.remove(metadata_file)
        print(f"Removed old metadata file: {metadata_file}", file=sys.stderr)

    discovery_timestamp = datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')

    metadata_content = f"""# Base Docker Image Discovery Metadata
# Generated by discover-base-build.py on {discovery_timestamp}

DOCKER_IMAGE_BASE={full_image}
REGISTRY={registry}
NAMESPACE={namespace}
IMAGE_NAME={image_name}
RESOLVED_TAG={timestamp_tag}
LATEST_TAG_QUERIED={latest_tag}
DISCOVERY_TIMESTAMP={discovery_timestamp}
"""

    with open(metadata_file, 'w') as f:
        f.write(metadata_content)

    print(f"Saved base build info to: {metadata_file}", file=sys.stderr)
    return metadata_file


def main():
    if len(sys.argv) < 2:
        print(f"Usage: {sys.argv[0]} <docker_image_base>", file=sys.stderr)
        return 1

    docker_image_base = sys.argv[1]

    # Skip if DOCKER_IMAGE_BASE is empty or not set
    if not docker_image_base or docker_image_base == '""' or docker_image_base == "''":
        print("DOCKER_IMAGE_BASE is empty - skipping discovery", file=sys.stderr)
        cleanup_metadata()
        return 0

    # Parse the image reference
    parsed = parse_docker_image(docker_image_base)
    if not parsed:
        print(f"ERROR: Could not parse DOCKER_IMAGE_BASE: {docker_image_base}", file=sys.stderr)
        return 1

    registry, namespace, image_name, tag = parsed

    # Only resolve if tag ends with 'latest'
    if not tag.endswith('latest'):
        print(f"Tag does not end with 'latest' ({tag}) - skipping discovery", file=sys.stderr)
        cleanup_metadata()
        return 0

    print(f"Discovering base image: {registry}/{namespace}/{image_name}:{tag}", file=sys.stderr)

    timestamp_tag = resolve_tag(registry, namespace, image_name, tag)
    if not timestamp_tag:
        print("ERROR: Could not resolve tag", file=sys.stderr)
        return 1

    print(f"Resolved to: {timestamp_tag}", file=sys.stderr)

    # Save metadata for traceability (includes resolved DOCKER_IMAGE_BASE)
    save_metadata(registry, namespace, image_name, tag, timestamp_tag)

    return 0


if __name__ == "__main__":
    sys.exit(main())
