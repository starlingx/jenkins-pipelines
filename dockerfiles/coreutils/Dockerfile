FROM debian:11

RUN apt-get update -y && \
    apt-get upgrade -y && \
    apt-get install -y bsdextrautils parallel && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

