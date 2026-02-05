FROM debian:bullseye-slim

ARG VERSION=1.0.0

LABEL org.opencontainers.image.title="Proxmox QDevice for Docker" \
      org.opencontainers.image.description="Corosync QNetd container for Proxmox HA clusters" \
      org.opencontainers.image.authors="Rémi KIRAGOSSIAN" \
      org.opencontainers.image.source="https://github.com/antibill51/synology-proxmox-qdevice" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${VERSION}"

RUN apt-get update && apt-get install -y --no-install-recommends \
    corosync-qnetd \
    openssh-server \
    supervisor \
    tini \
    procps \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /var/run/sshd /root/.ssh \
    && sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config \
    && sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config

COPY --chmod=755 entrypoint.sh healthcheck.sh auto_lock.sh /
COPY supervisord.conf /etc/supervisor/
COPY qnetd.sv.conf /etc/supervisor/conf.d/qnetd.conf
COPY sshd.sv.conf /etc/supervisor/conf.d/sshd.conf.disabled
COPY autolock.sv.conf /etc/supervisor/conf.d/autolock.conf.disabled

VOLUME ["/data"]
EXPOSE 22 5403

HEALTHCHECK --interval=30s --timeout=10s --retries=3 --start-period=20s \
    CMD ["/healthcheck.sh"]

ENTRYPOINT ["/usr/bin/tini", "--", "/entrypoint.sh"]
