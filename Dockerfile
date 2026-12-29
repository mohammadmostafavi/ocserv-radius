# Fedora ships ocserv linked against radcli >= 1.5, which sends the
# Message-Authenticator attribute required by patched RADIUS servers
# (BlastRADIUS / CVE-2024-3596). Debian's radcli 1.2.11 does not.
FROM fedora:45

RUN dnf -y install --setopt=install_weak_deps=False ocserv iptables-nft openssl \
 && dnf clean all

# radcli's stock dictionary lacks vendor attributes ocserv reads from RADIUS
# replies (per-user DNS and speed limits). Without them they are silently ignored.
RUN sed -i '/^END-VENDOR\tMicrosoft/i ATTRIBUTE\tMS-Primary-DNS-Server\t28\tipaddr\nATTRIBUTE\tMS-Secondary-DNS-Server\t29\tipaddr' /etc/radcli/dictionary \
 && printf '\nVENDOR\tRoaring-Penguin\t10055\nBEGIN-VENDOR\tRoaring-Penguin\nATTRIBUTE\tRP-Upstream-Speed-Limit\t1\tinteger\nATTRIBUTE\tRP-Downstream-Speed-Limit\t2\tinteger\nEND-VENDOR\tRoaring-Penguin\n' >> /etc/radcli/dictionary

COPY ocserv.conf /etc/ocserv/ocserv.conf
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 443/tcp 443/udp
ENTRYPOINT ["/entrypoint.sh"]
