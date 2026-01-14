#!/bin/bash
set -e

echo "==================================="
echo "🚀 Ubuntu Server Full Setup Script"
echo "==================================="

# ========================
# Mot de passe root
# ========================

read -p "👉 Nouveau mot de passe pour root : " root_pass
echo "root:$root_pass" | sudo chpasswd
echo "✅ Mot de passe root mis à jour."

# ==========================
# Création utilisateur sudo
# ==========================

read -p "👉 Nom du nouvel utilisateur sudo : " new_user
sudo adduser $new_user
sudo usermod -aG sudo $new_user
echo "✅ Utilisateur $new_user créé et ajouté au groupe sudo."

# ==============
# Sécuriser SSH
# ==============

read -p "👉 Nouveau port SSH (ex: 2203) : " ssh_port

SSHD_CONFIG="/etc/ssh/sshd_config"

# Backup une seule fois
if [ ! -f /etc/ssh/sshd_config.bak ]; then
    sudo cp $SSHD_CONFIG /etc/ssh/sshd_config.bak
fi

# ---- PORT SSH ---- 
if grep -q "^#\?Port " "$SSHD_CONFIG"; then
    sudo sed -i "s/^#\?Port .*/Port $ssh_port/" "$SSHD_CONFIG"
else
    echo "Port $ssh_port" | sudo tee -a "$SSHD_CONFIG"
fi

# ---- PERMIT ROOT LOGIN ----
if grep -q "^#\?PermitRootLogin" "$SSHD_CONFIG"; then
    sudo sed -i "s/^#\?PermitRootLogin.*/PermitRootLogin no/" "$SSHD_CONFIG"
else
    echo "PermitRootLogin no" | sudo tee -a "$SSHD_CONFIG"
fi

# ---- ALLOW USERS ----

if grep -q "^AllowUsers" "$SSHD_CONFIG"; then
    sudo sed -i "s/^AllowUsers.*/AllowUsers $new_user/" "$SSHD_CONFIG"
else
    echo "AllowUsers $new_user" | sudo tee -a "$SSHD_CONFIG"
fi

# ---- Validation AVANT restart ----

sudo sshd -t
if [ $? -ne 0 ]; then
    echo "❌ Erreur dans la configuration SSH. Annulation."
    sudo cp /etc/ssh/sshd_config.bak $SSHD_CONFIG
    exit 1
fi
sudo systemctl restart ssh
echo "✅ SSH sécurisé : port $ssh_port, root interdit, user autorisé : $new_user"


# ========================
# Mise à jour système
# ========================


sudo apt update && sudo apt upgrade -y
echo "✅ Système à jour."

# ========================
# Fail2ban
# ========================
sudo apt install -y fail2ban

sudo tee /etc/fail2ban/jail.local > /dev/null <<EOF
[DEFAULT]
bantime = 600
findtime = 600
maxretry = 5
banaction = iptables-multiport
logtarget = SYSLOG

[sshd]
enabled = true
port = $ssh_port
logpath = /var/log/auth.log
EOF

sudo systemctl enable fail2ban
sudo systemctl restart fail2ban
echo "✅ Fail2ban configuré."

# ========================
# Unattended upgrades
# ========================

sudo apt install -y unattended-upgrades
sudo dpkg-reconfigure --priority=low unattended-upgrades
echo "✅ unattended-upgrades activé."

# ========================
# bpytop + alias
# ========================

sudo apt install -y bpytop
echo "alias vichcheck='bpytop'" | sudo tee -a /home/$new_user/.bashrc
echo "alias vichcheck='bpytop'" | sudo tee -a /root/.bashrc
echo "✅ bpytop installé."

# ========================
# Docker + Compose
# ========================

echo "🐳 Installing latest Docker Engine..."

sudo apt update
sudo apt install -y ca-certificates curl gnupg lsb-release

sudo install -m 0755 -d /etc/apt/keyrings

curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg

echo \
"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
https://download.docker.com/linux/ubuntu \
$(lsb_release -cs) stable" | \
sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt update

sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

sudo systemctl enable docker
sudo systemctl start docker
echo "✅ Docker installé."

# ========================
# Docker group (sans reboot)
# ========================
sudo usermod -aG docker $new_user
newgrp docker <<EONG
echo "✅ Groupe docker pris en compte."
EONG

# ========================
# Réseaux & volumes Docker
# ========================
docker network create proxy || true
docker network create monitoring || true

docker volume create prometheus_data || true
docker volume create grafana_data || true
docker volume create portainer_data || true
docker volume create npm_data || true
docker volume create npm_letsencrypt || true

echo "✅ Réseaux et volumes Docker prêts."

# ========================
# Déploiement des configs
# ========================

echo "▶ Preparing config directories in /opt..."

sudo mkdir -p /opt/prometheus/config
sudo mkdir -p /opt/grafana/provisioning/datasources

echo "▶ Deploying config files..."

sudo cp prometheus.yml /opt/prometheus/config/prometheus.yml
sudo cp datasource.yml /opt/grafana/provisioning/datasources/prometheus.yml

sudo chmod 644 /opt/prometheus/config/prometheus.yml
sudo chmod 644 /opt/grafana/provisioning/datasources/prometheus.yml

echo "✅ Configs chargées dans /opt."

# ========================
# Lancement de la stack
# ========================

docker compose up -d

echo "🚀 Stack Docker démarrée."

# ========
# Résumé
# ==========

echo "==================================="
echo "🎉 Setup complet"
echo "- SSH port : $ssh_port"
echo "- User sudo : $new_user"
echo "- Docker prêt (sans reboot)"
echo "- Stack monitoring & proxy active"
echo "✅ Portainer lancé ➜ http://<votre_IP>:9000"
echo "✅ Nginx proxy manager lancé ➜ http://<votre_IP>:81"
echo "✅ Grafana lancé ➜ http://<votre_IP>:3000""
echo "===================================""


