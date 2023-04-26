#!/bin/bash

PROGNAME="${BASH_SOURCE[0]##*/}"
SRC_DIR=
DST_DIR=
CHECKSUM_FILES_LIST_FILE=
DST_CHECKSUMS_FILE=
CHANGE_OWNER=
CHANGE_GROUP=
JOBS=1

usage() {
    echo -n "\
Usage: $0 [OPTIONS...] SRC_DIR DST_DIR TMP_DIR

Archive SRC_DIR in DST_DIR, using TMP_DIR for temporary files.

 -j,--jobs=N        calculate checksums in parallel (default: 1)
    --owner=OWNER   set copied file's owner as specified
    --group=GROUP   set copied file's group as specified

    --output-checksums=CK_FILE
                    save StxChecksums to this file; by default print it to
                    STDOUT

    --checksum-hardlink=CK_LIST_FILE
                    Hardlink destination files if possible. CK_LIST_FILE
                    must contain a list of existing StxChecksums file names
                    from previously-archived directories, one per line.
                    We will use the files with matching properties & checksums
                    to create hard links in DST_DIR.

If executed by root, we will preserve owners/groups of the copied files,
unless they are overridden on the command line.

If this script is called by non-root, it will create all files with the
calling user's effective user & group ownership.

"
    exit 0
}

cmdline_error() {
    if [[ "$#" -gt 0 ]] ; then
        echo "ERROR:" "$@" >&2;
    fi
    echo "Type \`$0 --help' for more info" >&2
    exit 1
}

check_pipe_status() {
    local -a pipestatus=(${PIPESTATUS[*]})
    local -i i
    for ((i=0; i<${#pipestatus[*]}; ++i)) ; do
        [[ "${pipestatus[$i]}" -eq 0 ]] || return 1
    done
    return 0
}

# Process command line
temp=$(getopt -o h,j: --long help,jobs:,owner:,group:,output-checksums:,checksum-hardlink: -n "$PROGNAME" -- "$@") || cmdline_error
eval set -- "$temp"
while [[ "$#" -gt 0 ]] ; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        -j|--jobs)
            JOBS="$2"
            if [[ ! "$JOBS" =~ ^[0-9]{1,2}$ || "$JOBS" -le 0 || "$JOBS" -ge 99 ]] ; then
                cmdline_error "$1 must be an integer [1.99]"
            fi
            shift 2
            ;;
        --owner)
            CHANGE_OWNER="$2"
            shift 2
            ;;
        --group)
            CHANGE_GROUP="$2"
            shift 2
            ;;
        --checksum-hardlink)
            CHECKSUM_FILES_LIST_FILE="$2"
            shift 2
            ;;
        --output-checksums)
            DST_CHECKSUMS_FILE="$2"
            shift 2
            ;;
        --)
            shift
            break
            ;;
        *)
            cmdline_error
            ;;
    esac
done
[[ "$#" -ge 3 ]] || cmdline_error "not enough arguments"
[[ "$#" -le 3 ]] || cmdline_error "too many arguments"
SRC_DIR="$1"
DST_DIR="$2"
TMP_DIR="$3"

if [[ ! "$EGID" ]] ; then
    EGID="$(id -g)" || exit 1
fi

set -e

#
# Combine checksum list files into one
#
if [[ "$CHECKSUM_FILES_LIST_FILE" ]] ; then
    echo $'\n## Combining checksum lists into one' >&2
    combined_checksums_file="$TMP_DIR/combined_checksums.list"
    while read -r checksums_file ; do
        # skip empty lines and comments
        if echo "$checksums_file" | grep -E '^\s*(#.*)$' ; then
            continue
        fi
        # skip missing files
        [[ -f "$checksums_file" ]] || continue
        # add file path to the second token (file name)
        checksums_dir="$(dirname "$checksums_file")"
        awk -v "DIR=$checksums_dir/" '{ if (match($0, /^[[:space:]]*[^[:space:]]+[[:space:]]+/) >= 0) print substr($0, 1, RLENGTH) DIR substr($0, RLENGTH+1) }' \
            "$checksums_file"
    done <"$CHECKSUM_FILES_LIST_FILE" | sort >"$combined_checksums_file"
    check_pipe_status
fi

#
# Create source file lists
#

# Cretate a list file with each source file or dir + their stat properties
echo $'\n## Compiling file list: '"$SRC_DIR" >&2
full_list_file="$TMP_DIR/full.list"
( cd "$SRC_DIR" && find -printf 'type=%y owner=%U group=%G mode=%#m size=%s mtime=%T@ checksum= name=%p\n' ) \
    | sed 's#name=[.]/#name=#' \
    | sed 's#\(mtime=[0-9]\+\)[.][0-9]\+#\1#g' \
    >"${full_list_file}"
check_pipe_status

# Create another list file that contains only regular files, and fill in the
# "checksum=" field.
# Use "flock" when printing in xarg's sub-jobs, to avoid interleaved output.
echo $'\n## Calculating checksums: '"$SRC_DIR" >&2
regfile_list_file="$TMP_DIR/regfile.list"
if [[ "$JOBS" -eq 1 ]] ; then
    let xargs_max_args=256
else
    let xargs_max_args="8" # calculate checksums in chunks of 8 files in parallel
fi
export SRC_DIR
\grep '^type=f' "$full_list_file" | xargs -r -d '\n' -n $xargs_max_args --process-slot-var=OUT_SUFFIX -P $JOBS bash -c '
    for line in "$@" ; do
        name="${line##*name=}"
        flock -s "$SRC_DIR" echo "    SHA256 $name" >&2
        checksum="$(sha256sum "$SRC_DIR/$name" | awk "{print \$1}")"
        [[ -n "$checksum" ]] || exit 1
        output_line="${line/ checksum= / checksum=$checksum }"
        flock -s "$SRC_DIR" echo "$output_line"
    done
' unused_arg | sort -k 8 >"$regfile_list_file" || exit 1    # sort by the last field "name=..."
[[ "${PIPESTATUS[1]}" -eq 0 ]] || exit 1

# Create a list file that contains only directories
# Sort by the last field "name=..."
dir_list_file="$TMP_DIR/dir.list"
\grep '^type=d' "$full_list_file" | sort -k 8 >"$dir_list_file"

# Create a list file that contains all other entries (non-dirs & non-files)
other_list_file="$TMP_DIR/other.list"
\grep '^type=[^df]' "$full_list_file" | sort -k 8 >"$other_list_file"

#
# create directories
#
echo $'\n## Creating directories: '"$DST_DIR" >&2
while read -r line ; do
    [[ -n "$line" ]] || continue
    name="${line##*name=}"
    mode="$(echo "$line" | sed -n -r 's#.*mode=([0-9]+).*#\1#p')"
    install_args=()
    if [[ "$CHANGE_OWNER" ]] ; then
        install_args+=("--owner" "$CHANGE_OWNER")
    elif [[ $EUID -eq 0 ]] ; then
        owner="$(echo "$line" | sed -n -r 's#.*owner=([0-9]+).*#\1#p')"
        install_args+=("--owner" "$owner")
    fi
    if [[ "$CHANGE_GROUP" ]] ; then
        install_args+=("--group" "$CHANGE_GROUP")
    elif [[ $EUID -eq 0 ]] ; then
        group="$(echo "$line" | sed -n -r 's#.*group=([0-9]+).*#\1#p')"
        install_args+=("--group" "$group")
    fi
    echo "    MKDIR $name" >&2
    if [[ -e "$DST_DIR/$name" && ! -d "$DST_DIR/$name" ]] ; then
        \rm "$DST_DIR/$name" || exit 1
    fi
    install -d "${install_args[@]}" "$DST_DIR/$name"
done <"$dir_list_file"

#
# Copy or hardlink regular files
#
echo $'\n## Copying regular files: '"$SRC_DIR" >&2
if [[ "$DST_CHECKSUMS_FILE" ]] ; then
    DST_CHECKSUMS_FD=5
    exec 5<>"$DST_CHECKSUMS_FILE" || exit 1
else
    DST_CHECKSUMS_FD=1
fi
# read the list of regular files
while read -r line ; do
    [[ -n "$line" ]] || continue

    # source file name relative to SRC_DIR
    name="${line##*name=}"

    # source checksum
    checksum="$(echo "$line" | sed -n -r 's#.* checksum=([^[:space:]]+).*#\1#p')"
    [[ -n "$name" && -n "$checksum" ]] || continue

    # source owner; or a user-provided override
    install_args=()
    if [[ "$CHANGE_OWNER" ]] ; then
        owner="$CHANGE_OWNER"
        install_args+=("--owner" "$owner")
    elif [[ $EUID -eq 0 ]] ; then
        owner="$(echo "$line" | sed -n -r 's#.* owner=([0-9]+).*#\1#p')"
        install_args+=("--owner" "$owner")
    else
        owner=$EUID
    fi

    # source group; or a user-provided override
    if [[ "$CHANGE_GROUP" ]] ; then
        group="$CHANGE_GROUP"
        install_args+=("--group" "$group")
    elif [[ $EGID -eq 0 ]] ; then
        group="$(echo "$line" | sed -n -r 's#.* group=([0-9]+).*#\1#p')"
        install_args+=("--group" "$group")
    else
        group=$EGID
    fi

    # source file's mode/permissions
    mode="$(echo "$line" | sed -n -r 's#.* mode=([^[:space:]]+).*#\1#p')"

    # Search for the checksum in an older StxChecksums file
    if [[ "$CHECKSUM_FILES_LIST_FILE" ]] ; then
        matching_checksums_file="$TMP_DIR/matching_checksums.list"
        if \grep "^$checksum " "$combined_checksums_file" >"$matching_checksums_file" ; then
            (
                # As we read previosuly-archived files properties from StxChecksums,
                # make sure they have not changed compared to the actual files on disk.
                while read -r ref_checksum ref_name ref_size ref_mtime ref_dev ref_inode ref_path x_rest ; do
                    [[ -f "$ref_path" ]] || continue
                    # read on-disk file properties
                    ref_stat=($(stat -c '%s %Y %u %g %#04a' "$ref_path" || true))
                    [[ "${#ref_stat[@]}" -eq 5 ]] || continue

                    # on-disk size does not match StxChecksums
                    ref_ondisk_size="${ref_stat[0]}"
                    [[ "$ref_size" == "$ref_ondisk_size" ]] || continue

                    # on-disk mtime does not match StxChecksums
                    ref_ondisk_mtime="${ref_stat[1]}"
                    [[ "${ref_mtime}" == "$ref_ondisk_mtime" ]] || continue

                    # on-disk owner does not match requested owner
                    ref_ondisk_owner="${ref_stat[2]}"
                    [[ "${owner}" == "$ref_ondisk_owner" ]] || continue

                    # on-disk group does not match requested group
                    ref_ondisk_group="${ref_stat[3]}"
                    [[ "${group}" == "$ref_ondisk_group" ]] || continue

                    # on-disk mode does not match the mode of the source file
                    ref_ondisk_mode="${ref_stat[4]}"
                    [[ "${mode}" == "$ref_ondisk_mode" ]] || continue

                    # At this point checksum, size, mtime, mode, owner, group and checksums of the
                    # exsiting file match with the file we are trying to copy. 
                    # Use that file to create a hardlink.
                    echo "    LINK $name (from $ref_name)" >&2
                    if ln -f "$ref_name" "${DST_DIR}/$name" ; then
                        echo "$checksum $name $ref_size $ref_mtime $ref_dev $ref_inode $DST_DIR/$name"
                        exit 0
                    fi
                done <"$matching_checksums_file"
                # checksum not found in older archives
                exit 1
            ) && continue || true
        fi
    fi

    # No matching files found: really copy it

    if [[ -e "$DST_DIR/$name" ]] ; then
        \rm "$DST_DIR/$name" || exit 1
    fi

    # source file's size & mtime
    size="$(echo "$line" | sed -n -r 's#.* size=([^[:space:]]+).*#\1#p')"
    mtime="$(echo "$line"  | sed -n -r 's#.* mtime=([^[:space:]]+).*#\1#p')"

    # copy it to $DST_DIR
    echo "    COPY $name" >&2
    rm -f "$DST_DIR/$name"
    install --preserve-timestamps "${install_args[@]}" --mode="$mode" -T "$SRC_DIR/$name" "$DST_DIR/$name" || exit 1

    # check destination file properties
    dst_stat=($(stat -c '%s %d %i' "$DST_DIR/$name")) || exit 1
    dst_size="${dst_stat[0]}"
    dst_dev="${dst_stat[1]}"
    dst_ino="${dst_stat[2]}"

    # file changed while copying
    if [[ "$dst_size" != "$size" ]] ; then
        echo "ERROR: $SRC_DIR/$name changed while copying!" >&2
        exit 1
    fi

    # print out a line for StxChecksums using source file properties (preserved
    # during copying), but with destination file's dev & ino.
    echo "$checksum $name $size $mtime $dst_dev $dst_ino $DST_DIR/$name"
done <"$regfile_list_file" >&$DST_CHECKSUMS_FD

#
# copy special files
#
echo  $'\n## Copying special files: '"$DST_DIR" >&2
while read -r line ; do
    [[ -n "$line" ]] || continue
    name="${line##*name=}"
    type="$(echo "$line" | sed 's#^type=\(.\) .*#\1#g')"
    [[ -n "$name" && -n "$type" ]] || continue
    echo "    CREATE type=$type $name" >&2
    if [[ -e "$DST_DIR/$name" ]] ; then
        rm "$DST_DIR/$name" || exit 1
    fi
    cp -a --no-dereference "$SRC_DIR/$name" "$DST_DIR/$name" || exit 1
    if [[ "$CHANGE_OWNER" || "$CHANGE_GROUP" ]] ; then
        chown_arg=
        if [[ "$CHANGE_OWNER" ]] ; then
            chown_arg="$CHANGE_OWNER"
        fi
        if [[ "$CHANGE_GROUP" ]] ; then
            chown_arg+=":$CHANGE_GROUP"
        fi
        chown --no-dereference "$chown_arg" "$DST_DIR/$name" || exit 1
    fi
done <"$other_list_file"

