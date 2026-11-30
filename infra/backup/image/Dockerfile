FROM alpine:3.24.4

RUN apk add --no-cache \
    bash \
    curl \
    openssh-client \
    restic \
    tzdata

COPY common.sh backup-containers.sh backup-data.sh /usr/local/bin/
RUN chmod 0755 /usr/local/bin/common.sh /usr/local/bin/backup-containers.sh /usr/local/bin/backup-data.sh
