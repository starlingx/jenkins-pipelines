FROM debian:12

RUN apt-get update -y && \
    apt-get upgrade -y && \
    apt-get install -y bsdextrautils parallel python3 && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

