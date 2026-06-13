FROM debian:bullseye

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential bc cpio \
    wget xz-utils ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY build.sh /build.sh
RUN chmod +x /build.sh

ENTRYPOINT ["/build.sh"]
