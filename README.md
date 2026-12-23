# Cerberus

<p align="center">
  <img src="assets/images/logo.png" alt="Cerberus" width="240">
</p>

Cerberus is a self-hosted personal VPN gateway and DNS filtering solution running on a Raspberry Pi with Ubuntu Server and Docker Compose.

The project combines secure remote access, network-wide ad blocking, and recursive DNS resolution into a single, lightweight infrastructure stack.

## Core Components

- **WireGuard** — secure VPN connectivity and remote access to the home network.
- **Pi-hole** — DNS-based ad and tracker blocking.
- **Unbound** — private recursive DNS resolver, reducing reliance on third-party DNS providers.
- **Docker Compose** — containerized deployment and service management.

## Goals

- Secure access to the home network from anywhere.
- Network-wide ad and tracker filtering.
- Private DNS resolution with Unbound.
- Reproducible, maintainable, and self-hosted infrastructure.

## Current services

| Service | Status | Role |
|---------|--------|------|
| Unbound | available | Recursive DNS resolver on the internal Docker network |
| Pi-hole | available | DNS filtering and web UI; forwards queries to Unbound |
| WireGuard | TBD | VPN gateway |

DNS flow for the current stack:

```text
Client → Pi-hole → Unbound → recursive resolution
```

## Prerequisites

Target host:

- Raspberry Pi 4/5
- Ubuntu Server 64-bit
- Docker Engine and the Docker Compose plugin
- A static LAN address for the Pi

On Ubuntu, `systemd-resolved` usually occupies port 53. Disable the stub listener before starting Pi-hole:

```bash
sudo mkdir -p /etc/systemd/resolved.conf.d
sudo tee /etc/systemd/resolved.conf.d/cerberus.conf >/dev/null <<'EOF'
[Resolve]
DNSStubListener=no
EOF
sudo systemctl restart systemd-resolved
```

Confirm that nothing else is listening on DNS and the web UI ports:

```bash
sudo ss -lntup | grep -E ':53|:8080'
```

## Configuration

1. Clone the repository and enter the project directory.

2. Generate `.env`:

```bash
./scripts/generate_env.sh
```

The script detects `TZ` and `HOST_IP`, generates `PIHOLE_PASSWORD`, and fills the remaining values from [`.env.example`](.env.example). Existing values are kept. To rewrite `.env` from scratch:

```bash
./scripts/generate_env.sh --force
```

3. Review `.env` and adjust it for the host:

| Variable | Purpose |
|----------|---------|
| `TZ` | Host timezone |
| `HOST_IP` | LAN address of the Pi; Pi-hole binds DNS and the web UI to this address |
| `NETWORK_SUBNET` | Docker network subnet |
| `PIHOLE_IPV4` | Pi-hole address on the Docker network |
| `UNBOUND_IPV4` | Unbound address on the Docker network |
| `PIHOLE_DNS_PORT` | Host DNS port published on `HOST_IP` |
| `PIHOLE_WEB_PORT` | Host port for the Pi-hole web UI |
| `UNBOUND_PORT` | Unbound listen port; must match `port` in [`data/unbound/unbound.conf`](data/unbound/unbound.conf) |
| `PIHOLE_IMAGE` | Pi-hole image tag |
| `UNBOUND_IMAGE` | Unbound image tag |
| `PIHOLE_PASSWORD` | Pi-hole web UI and API password |

4. Keep Unbound listening on the same port as `UNBOUND_PORT`:

```conf
server:
    port: 5335
```

## Start

```bash
docker compose up -d
```

Check that both containers are running:

```bash
docker compose ps
docker compose logs -f
```

Pi-hole publishes:

- DNS: `${HOST_IP}:${PIHOLE_DNS_PORT}` TCP/UDP
- Web UI: `http://${HOST_IP}:${PIHOLE_WEB_PORT}/admin`

Sign in to the web UI with `PIHOLE_PASSWORD` from `.env`.

## Verify

Load the values from `.env`, then query Pi-hole:

```bash
set -a
source .env
set +a
dig @"${HOST_IP}" -p "${PIHOLE_DNS_PORT}" example.com
```

A successful answer confirms that Pi-hole is accepting queries and resolving them through Unbound.

Point LAN clients, or the router DHCP DNS setting, to `HOST_IP`. After that, DNS traffic from the home network goes through Pi-hole and Unbound.

## Stop

```bash
docker compose down
```

Runtime data stays in `data/pihole` and `data/unbound`.

## WireGuard

TBD
