# ocserv + RADIUS in Docker

[فارسی](README.fa.md)

A Docker image and Compose setup for [ocserv](https://ocserv.openconnect-vpn.net/) (OpenConnect VPN server, compatible with Cisco AnyConnect / Secure Client) that uses an external RADIUS server for:

- **Authentication**: username and password are checked by RADIUS.
- **Authorization**: per-user settings (IP address, routes, DNS, speed limits, session timeout, group) come from the RADIUS reply.
- **Accounting**: session start, interim updates and stop records, with traffic counters, are sent to RADIUS.

All RADIUS connection settings come from environment variables.

## Contents

- [Files](#files)
- [Requirements](#requirements)
- [One-line install](#one-line-install)
- [Quick start](#quick-start)
- [Environment variables](#environment-variables)
- [TLS certificate](#tls-certificate)
- [VPN network settings](#vpn-network-settings)
- [Setting up the RADIUS server](#setting-up-the-radius-server)
- [Per-user authorization with RADIUS attributes](#per-user-authorization-with-radius-attributes)
- [Groups](#groups)
- [Accounting](#accounting)
- [Connecting clients](#connecting-clients)
- [Day-to-day operations](#day-to-day-operations)
- [Troubleshooting](#troubleshooting)
- [Security notes](#security-notes)

## Files

| File | Purpose |
|------|---------|
| `Dockerfile` | Fedora 45 image with ocserv 1.5 and radcli |
| `entrypoint.sh` | Writes the RADIUS client config from environment variables, creates a self-signed certificate if none is mounted, enables NAT, starts ocserv |
| `ocserv.conf` | ocserv configuration (RADIUS auth + accounting, VPN network, DNS, TLS) |
| `docker-compose.yml` | Service definition: ports, capabilities, environment, certificate volume |
| `.env.example` | Template for your `.env` file |
| `install.sh` | One-line installer: checks Docker, asks for the settings, writes `.env`, starts the service |

### Why Fedora and not Debian?

Most RADIUS servers now reject requests that lack a `Message-Authenticator` attribute. This is the fix for the BlastRADIUS vulnerability ([CVE-2024-3596](https://blastradius.fail/)). Debian's ocserv is built against radcli 1.2.11, which never sends that attribute, so every login times out. Fedora's ocserv uses radcli 1.5 or newer, which does.

## Requirements

- Docker with the Compose plugin
- A Linux host with the `tun` kernel module (`/dev/net/tun`)
- A reachable RADIUS server (FreeRADIUS, Microsoft NPS, IBSng, or any RFC 2865 server)
- Port 443 TCP and UDP open on the host firewall

## One-line install

On a Linux server with Docker installed:

```sh
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/mohammadmostafavi/ocserv-radius/main/install.sh)" @ install
```

The installer:

1. Checks that Docker and the Compose plugin are installed and running. If Docker is missing, it prints how to install it and stops.
2. Downloads this repository to `/opt/ocserv-radius`.
3. Asks for the RADIUS server, shared secret, ports, NAS-Identifier, VPN domain and VPN port.
4. Writes `/opt/ocserv-radius/.env`, readable only by root.
5. Builds the image, starts the service and prints the server address and certificate pin.

Example session:

```
RADIUS server address: 10.0.0.10
RADIUS shared secret:
RADIUS authentication port [1812]:
RADIUS accounting port [1813]:
NAS-Identifier [ocserv]:
VPN domain or public IP [vpn.example.com]: vpn.example.com
VPN port (TCP and UDP) [443]:
Saved /opt/ocserv-radius/.env
...
ocserv is running.

  Server address : vpn.example.com
  Certificate pin: pin-sha256:FppWNRV1czIYRRWT6VZA+HyraMdHKUXxGu//cwDDj50=
  Install dir    : /opt/ocserv-radius
```

Values can't contain spaces, quotes or backslashes, because of how radcli and `.env` read them.

**Update:** run the same command again. Your current answers are the defaults, so press Enter to keep each one. Local edits to project files such as `ocserv.conf` are overwritten by the download, but `.env` and `certs/` are kept.

**Uninstall** (removes the container, the image and `/opt/ocserv-radius`, including `.env` and certificates):

```sh
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/mohammadmostafavi/ocserv-radius/main/install.sh)" @ uninstall
```

To install somewhere else, set `INSTALL_DIR`, for example `sudo INSTALL_DIR=/srv/ocserv bash -c "$(curl ...)" @ install`. Use the same `INSTALL_DIR` for uninstall.

## Quick start

Manual setup, without the installer:

```sh
git clone <this-repo> ocserv && cd ocserv
cp .env.example .env
```

Edit `.env` and set at least the RADIUS server and shared secret:

```sh
RADIUS_SERVER=10.0.0.10
RADIUS_SECRET=MyStrongSharedSecret
VPN_DOMAIN=vpn.example.com
```

Build and start:

```sh
docker compose up -d --build
docker compose logs -f ocserv
```

A healthy start looks like this:

```
note: vhost:default: setting 'radius' as primary authentication method
note: setting 'radius' as accounting method
note: setting 'radius' as supplemental config option
listening (TCP) on 0.0.0.0:443...
listening (UDP) on 0.0.0.0:443...
```

Then connect a client (see [Connecting clients](#connecting-clients)).

## Environment variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `RADIUS_SERVER` | yes | | RADIUS server hostname or IP address |
| `RADIUS_SECRET` | yes | | Shared secret configured for this client on the RADIUS server |
| `RADIUS_AUTH_PORT` | no | `1812` | Authentication port |
| `RADIUS_ACCT_PORT` | no | `1813` | Accounting port |
| `RADIUS_NAS_IDENTIFIER` | no | `ocserv` | Value sent as `NAS-Identifier` |
| `RADIUS_TIMEOUT` | no | `10` | Seconds to wait for a reply |
| `RADIUS_RETRIES` | no | `3` | Retries before giving up |
| `RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR` | no | `yes` | Set to `no` only for old RADIUS servers that omit `Message-Authenticator` in replies |
| `VPN_DOMAIN` | no | `vpn.example.com` | Common name of the auto-generated self-signed certificate |
| `VPN_PORT` | no | `443` | Host port for the VPN, TCP and UDP |

If `RADIUS_SERVER` or `RADIUS_SECRET` is missing, `docker compose` refuses to start with an error like:

```
required variable RADIUS_SERVER is missing a value: set RADIUS_SERVER in .env
```

The RADIUS client config is rewritten from these variables on every container start. To change a value, edit `.env` and run `docker compose up -d`.

## TLS certificate

If `./certs/server-cert.pem` doesn't exist, a self-signed certificate is created on first start and saved in `./certs/`. Clients will show a certificate warning with it.

For production, use a real certificate, for example from Let's Encrypt:

```sh
mkdir -p certs
cp /etc/letsencrypt/live/vpn.example.com/fullchain.pem certs/server-cert.pem
cp /etc/letsencrypt/live/vpn.example.com/privkey.pem   certs/server-key.pem
docker compose restart ocserv
```

After renewing the certificate, copy the files again and restart the container.

## VPN network settings

These are set in `ocserv.conf`, which is baked into the image. After editing it, rebuild with `docker compose up -d --build`.

```ini
ipv4-network = 192.168.99.0/24   # address pool for clients
dns = 1.1.1.1                    # DNS pushed to clients
dns = 8.8.8.8
route = default                  # send all traffic through the VPN
max-same-clients = 0             # no limit here; RADIUS enforces simultaneous logins
```

ocserv doesn't limit simultaneous logins (`max-same-clients = 0`). Enforce the limit on the RADIUS server instead, for example with `Simultaneous-Use` in FreeRADIUS. It counts open sessions from the accounting records ocserv sends. Reconnects that reuse a session cookie, such as roaming or a short network drop, don't authenticate again, so they don't count as new logins.

Split tunnel example, where only company networks go through the VPN:

```ini
route = 10.0.0.0/8
route = 172.16.0.0/12
```

Any of these can be overridden per user by RADIUS (see the next sections).

To use a different host port, for example when 443 is taken, set `VPN_PORT` in `.env` and run `docker compose up -d`:

```sh
VPN_PORT=8443
```

## Setting up the RADIUS server

The RADIUS server must know this VPN server as a client (NAS), with the same shared secret as `RADIUS_SECRET`. Requests come from the Docker host's IP address.

### FreeRADIUS example

`/etc/freeradius/3.0/clients.conf`:

```
client ocserv {
    ipaddr = 203.0.113.5          # public or LAN IP of the Docker host
    secret = MyStrongSharedSecret
    shortname = ocserv
}
```

`/etc/freeradius/3.0/mods-config/files/authorize` (a simple user, all settings from `ocserv.conf`):

```
alice Cleartext-Password := "alice-password"
```

Restart FreeRADIUS, then test from any machine with `radtest`:

```sh
radtest alice alice-password 10.0.0.10 0 MyStrongSharedSecret
```

## Per-user authorization with RADIUS attributes

`ocserv.conf` uses `groupconfig=true`, so these attributes in an `Access-Accept` reply are applied to that user's session:

| Attribute | Effect | Example |
|-----------|--------|---------|
| `Framed-IP-Address` | Fixed IPv4 address for the user | `192.168.99.50` |
| `Framed-IP-Netmask` | Netmask for that address | `255.255.255.0` |
| `Framed-Route` | Route pushed to the client (CIDR). Replaces the routes in `ocserv.conf` for this user | `"10.20.0.0/16"` |
| `MS-Primary-DNS-Server` | First DNS server | `9.9.9.9` |
| `MS-Secondary-DNS-Server` | Second DNS server | `149.112.112.112` |
| `Session-Timeout` | Maximum session length, in seconds | `28800` |
| `Acct-Interim-Interval` | Interval of accounting updates, in seconds | `300` |
| `RP-Upstream-Speed-Limit` | Client upload limit, in kilobytes/s | `1024` |
| `RP-Downstream-Speed-Limit` | Client download limit, in kilobytes/s | `4096` |
| `Class` | Group name (see [Groups](#groups)) | `"vip"` |
| `Framed-IPv6-Address`, `Framed-IPv6-Prefix`, `DNS-Server-IPv6-Address` | IPv6 equivalents | |

FreeRADIUS example with a fixed IP, split tunnel, custom DNS, an 8-hour session limit and speed limits:

```
bob Cleartext-Password := "bob-password"
    Framed-IP-Address = 192.168.99.50,
    Framed-Route = "10.20.0.0/16",
    MS-Primary-DNS-Server = 9.9.9.9,
    Session-Timeout = 28800,
    Acct-Interim-Interval = 300,
    RP-Upstream-Speed-Limit = 1024,
    RP-Downstream-Speed-Limit = 4096
```

After `bob` connects, `occtl` shows the applied settings:

```
$ docker compose exec ocserv occtl show user bob
	Username: bob   Groupname: (none)
	IPv4: 192.168.99.50   P-t-P IPv4: 192.168.99.1
	DNS: 9.9.9.9
	Routes: 10.20.0.0/255.255.0.0
```

and `occtl -j show user bob` includes `"Limit RX": "1.0 MB/s"` and `"Limit TX": "4.1 MB/s"`. RX is what the server receives from the client, so it is the client's upload.

The image adds the `MS-*-DNS-Server` and `RP-*-Speed-Limit` attributes to radcli's dictionary. The stock dictionary lacks them, and ocserv would silently ignore those attributes.

## Groups

RADIUS can put a user in a group with the `Class` attribute, either as a plain name (`"vip"`) or as `"OU=vip;staff"`. ocserv only accepts groups it knows, so list them in `ocserv.conf`:

```ini
select-group = vip
select-group = staff
```

RADIUS user:

```
carol Cleartext-Password := "carol-password"
    Class = "vip"
```

`occtl show user carol` then shows `Groupname: vip`. The group appears in `occtl` output and accounting, and users can pick it from the group list in AnyConnect clients.

ocserv doesn't allow `config-per-group` or `config-per-user` files together with RADIUS `groupconfig`. It fails to start with `specified config-per-user or config-per-group but supplemental config is 'radius'`. Send group-specific settings (routes, DNS, limits) as RADIUS attributes instead. In FreeRADIUS, you can do this with a `DEFAULT` entry that matches the group or with unlang policies.

## Accounting

ocserv sends `Accounting-Request` packets to `RADIUS_SERVER:RADIUS_ACCT_PORT`:

- **Start** when a user connects
- **Interim-Update** every `stats-report-time` seconds (360 in `ocserv.conf`). A RADIUS `Acct-Interim-Interval` overrides this per user.
- **Stop** when the user disconnects, with `Acct-Input-Octets`, `Acct-Output-Octets` and `Acct-Session-Time`

ocserv doesn't send `NAS-Port`. The default FreeRADIUS `acct_unique` policy uses it, so remove `NAS-Port` from the `acct_unique` section if accounting records collide.

## Connecting clients

### OpenConnect (Linux, macOS, Windows)

```sh
sudo openconnect vpn.example.com
```

If you use a non-standard port: `sudo openconnect vpn.example.com:8443`

With the self-signed certificate, openconnect refuses the server and prints its `pin-sha256:...` fingerprint. Check the fingerprint on the server, then trust it explicitly:

```sh
# on the server
openssl x509 -in certs/server-cert.pem -pubkey -noout \
  | openssl pkey -pubin -outform der \
  | openssl dgst -sha256 -binary | base64

# on the client
sudo openconnect --servercert pin-sha256:<base64-from-above> vpn.example.com
```

Non-interactive login, for scripts:

```sh
echo 'alice-password' | sudo openconnect --user alice --passwd-on-stdin vpn.example.com
```

### Cisco AnyConnect / Secure Client, and mobile apps

Enter `vpn.example.com` (or `vpn.example.com:8443`) as the server address and log in with the RADIUS username and password. `cisco-client-compat = true` is enabled in `ocserv.conf`. On Android and iOS you can also use the official OpenConnect or AnyConnect-compatible apps.

## Day-to-day operations

```sh
# logs
docker compose logs -f ocserv

# connected users
docker compose exec ocserv occtl show users

# details of one user (IP, DNS, routes, traffic)
docker compose exec ocserv occtl show user alice

# kick a user
docker compose exec ocserv occtl disconnect user alice

# server status
docker compose exec ocserv occtl show status

# apply a new .env (RADIUS settings)
docker compose up -d

# apply changes to ocserv.conf or the Dockerfile
docker compose up -d --build
```

## Troubleshooting

**Every login hangs, then fails. The log shows `error receiving sec-mod reply: Connection timed out`.**
ocserv gets no usable reply from RADIUS. Check, in this order:
1. The RADIUS server is reachable from the Docker host on UDP 1812/1813. A firewall in between often blocks these ports.
2. The RADIUS server has this host's IP as a client, with exactly the same secret as `RADIUS_SECRET`.
3. The RADIUS server log. FreeRADIUS logs requests rejected for a missing `Message-Authenticator` as `Packet does not contain required Message-Authenticator attribute`. This image sends the attribute. If you still see the message, the request isn't coming from this image.

**Logins fail only with an old RADIUS server, and the server log shows nothing wrong.**
The server probably doesn't include `Message-Authenticator` in its replies, so radcli discards them. Update the server if possible. If not, set `RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR=no` in `.env` and run `docker compose up -d`. This weakens protection against BlastRADIUS.

**`Login failed.` for a user that should work.**
RADIUS replied `Access-Reject`. Check the RADIUS log for the reason: wrong password, unknown user, or a policy rule.

**Connected, but there's no internet.**
Check that the container has `NET_ADMIN`, `/dev/net/tun` and `net.ipv4.ip_forward=1` (all in `docker-compose.yml`), and that the host firewall allows forwarding. Check the NAT rule with:
```sh
docker compose exec ocserv iptables -t nat -S POSTROUTING
```

**A RADIUS attribute has no effect.**
- Check that the attribute is in the RADIUS server's `Access-Accept`. Run FreeRADIUS in debug mode (`freeradius -X`) to see the reply.
- `Class` groups must be listed with `select-group` in `ocserv.conf`.
- `Framed-Route` must be in CIDR form, such as `"10.20.0.0/16"`.

**`specified config-per-user or config-per-group but supplemental config is 'radius'`**
See [Groups](#groups). Per-group files can't be used with RADIUS `groupconfig`.

**Certificate warning in the client.**
You are using the self-signed certificate. See [TLS certificate](#tls-certificate).

## Security notes

- Use a long random `RADIUS_SECRET`. Never commit `.env`.
- RADIUS over UDP isn't encrypted (only the password field is obfuscated). Keep RADIUS traffic on a private network or a VPN between the two servers.
- Allow UDP 1812/1813 on the RADIUS server only from this host's IP.
- Use a real TLS certificate in production.
- Keep `RADIUS_REQUIRE_MESSAGE_AUTHENTICATOR=yes` unless your RADIUS server can't support it.
