#!/usr/bin/env bash
# Inzo — the shops' server (inzoshop.ir, *.inzoshop.ir, sellers' own domains).
# Caddy in front: HTTPS for every shop address by itself, then the request goes on
# to the shop code that stays on Inzo's host (ORIGIN below). No database here.
#
# Run once as root on a fresh Ubuntu 24.04 / 26.04:
#   bash install.sh
# Running it again is safe (keeps the key it made the first time).
set -euo pipefail

ORIGIN="shops.inzochat.ir"          # subdomain on Inzo's cPanel host, docroot = the shop folder
ME_IP="$(curl -4 -s --max-time 5 https://api.ipify.org || hostname -I | awk '{print $1}')"

[ "$(id -u)" = 0 ] || { echo "Run as root."; exit 1; }
. /etc/os-release
echo "== Ubuntu $VERSION_ID, this server: $ME_IP"

echo "== 1/6 Swap (2 GB) so 1 GB of RAM is enough"
if ! swapon --show | grep -q /swapfile; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  echo 'vm.swappiness=10' > /etc/sysctl.d/99-inzo.conf && sysctl -q -p /etc/sysctl.d/99-inzo.conf
fi

echo "== 2/6 Updates (security updates also install themselves from now on)"
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
apt-get update -q
apt-get -y -q upgrade
apt-get -y -q install curl gnupg debian-keyring debian-archive-keyring apt-transport-https ufw unattended-upgrades openssl
dpkg-reconfigure -f noninteractive unattended-upgrades >/dev/null

echo "== 3/6 Caddy (official package)"
if ! command -v caddy >/dev/null; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -q && apt-get -y -q install caddy
fi

echo "== 4/6 Key between this server and Inzo's host"
mkdir -p /etc/caddy
if [ ! -s /etc/caddy/inzo.env ]; then
  echo "INZO_PROXY_KEY=$(openssl rand -hex 24)" > /etc/caddy/inzo.env
fi
chmod 640 /etc/caddy/inzo.env && chown root:caddy /etc/caddy/inzo.env
mkdir -p /etc/systemd/system/caddy.service.d
cat > /etc/systemd/system/caddy.service.d/inzo.conf <<'EOF'
[Service]
EnvironmentFile=/etc/caddy/inzo.env
EOF

echo "== 5/6 Caddy settings"
cat > /etc/caddy/Caddyfile <<EOF
{
	# a certificate only for addresses Inzo's host says are ours (inzoshop.ir, a published shop, a seller's domain)
	on_demand_tls {
		ask https://$ORIGIN/_tls
	}
}

(to_inzo) {
	encode zstd gzip
	reverse_proxy https://$ORIGIN {
		header_up Host $ORIGIN
		header_up X-Forwarded-Host {host}
		header_up X-Inzo-Proxy {env.INZO_PROXY_KEY}
		transport http {
			dial_timeout 10s
			response_header_timeout 60s
		}
	}
	header {
		-Server
		Strict-Transport-Security "max-age=31536000"
		X-Content-Type-Options nosniff
		Referrer-Policy strict-origin-when-cross-origin
	}
	log {
		output file /var/log/caddy/shops.log {
			roll_size 20MiB
			roll_keep 5
		}
	}
}

https:// {
	tls {
		on_demand
	}
	import to_inzo
}

http:// {
	redir https://{host}{uri} 308
}
EOF
mkdir -p /var/log/caddy && chown caddy:caddy /var/log/caddy
caddy fmt --overwrite /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile >/dev/null
# validate (run as root) may create the log file: hand it back to caddy, or caddy can't start
chown -R caddy:caddy /var/log/caddy
systemctl daemon-reload
systemctl enable -q caddy
systemctl restart caddy

echo "== 6/6 Firewall: only SSH, 80 and 443"
ufw allow OpenSSH >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw --force enable >/dev/null

KEY="$(cut -d= -f2 /etc/caddy/inzo.env)"
cat <<EOF

=====================================================================
 Done. Caddy is running.

 Put these two lines in config.php on Inzo's host (cPanel), yourself:

   'shop_proxy_ip'  => '$ME_IP',
   'shop_proxy_key' => '$KEY',

 Do not paste the key in any chat.
 After that, check from this server (should print 200):
   curl -s -o /dev/null -w '%{http_code}\\n' -H "X-Inzo-Proxy: \$(cut -d= -f2 /etc/caddy/inzo.env)" "https://$ORIGIN/_tls?domain=inzoshop.ir"
=====================================================================
EOF
