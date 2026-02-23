
#  REPLICATION POSTGRESQL CHIFFREE (NIVEAU BANQUE)
# Primary : 10.0.0.10
# Standby : 10.0.0.11
# ==========================================================


# 1 CONFIGURATION PRIMARY SERVER
# ==========================================================

# --- postgresql.conf (PRIMARY) ---
cat >> /etc/postgresql/14/main/postgresql.conf <<EOF

# --- SSL OBLIGATOIRE ---
ssl = on
ssl_cert_file = 'server.crt'
ssl_key_file = 'server.key'
ssl_ca_file = 'ca.crt'
ssl_min_protocol_version = 'TLSv1.2'

# --- REPLICATION BANCAIRE ---
wal_level = replica
max_wal_senders = 10
max_replication_slots = 10
wal_keep_size = 512MB
hot_standby = on
archive_mode = on
archive_command = 'test ! -f /var/lib/postgresql/wal_archive/%f && cp %p /var/lib/postgresql/wal_archive/%f'
EOF


# --- pg_hba.conf (PRIMARY) ---
cat >> /etc/postgresql/14/main/pg_hba.conf <<EOF

# Replication chiffrée uniquement
hostssl replication replicator 10.0.0.11/32 cert clientcert=verify-full
EOF


# --- Création utilisateur réplication ---
sudo -u postgres psql <<EOF
CREATE ROLE replicator WITH REPLICATION LOGIN;
EOF


# --- Création slot réplication (sécurisé) ---
sudo -u postgres psql <<EOF
SELECT * FROM pg_create_physical_replication_slot('bank_slot_1');
EOF


# --- Redémarrage PRIMARY ---
systemctl restart postgresql


# 2 CONFIGURATION STANDBY SERVER
# ==========================================================

# Arrêt PostgreSQL
systemctl stop postgresql

# Nettoyage ancien data directory
rm -rf /var/lib/postgresql/14/main/*

# Backup initial sécurisé via TLS
sudo -u postgres pg_basebackup \
  -h 10.0.0.10 \
  -D /var/lib/postgresql/14/main \
  -U replicator \
  -Fp -Xs -P -R \
  --slot=bank_slot_1 \
  --create-slot \
  --wal-method=stream \
  --sslmode=verify-full

# 3 CONFIGURATION STANDBY SSL
# ==========================================================

# Copier certificats
cp server.crt /var/lib/postgresql/14/main/
cp server.key /var/lib/postgresql/14/main/
cp ca.crt /var/lib/postgresql/14/main/

chown postgres:postgres /var/lib/postgresql/14/main/server.*
chmod 600 /var/lib/postgresql/14/main/server.key

# Ajouter SSL dans postgresql.conf (STANDBY)
cat >> /etc/postgresql/14/main/postgresql.conf <<EOF

ssl = on
ssl_cert_file = 'server.crt'
ssl_key_file = 'server.key'
ssl_ca_file = 'ca.crt'
hot_standby = on
EOF



# 4 DÉMARRAGE STANDBY
# ==========================================================

systemctl start postgresql


# 5 VERIFICATION SECURITE REPLICATION
# ==========================================================

# Sur PRIMARY :
sudo -u postgres psql -c "
SELECT client_addr, state, sync_state, ssl
FROM pg_stat_replication;
"

# Sur STANDBY :
sudo -u postgres psql -c "
SELECT status, conninfo
FROM pg_stat_wal_receiver;
"


# 6 CONTROLE CONFORMITE BANCAIRE
# ==========================================================

# Vérifier connexions SSL actives
sudo -u postgres psql -c "
SELECT usename, ssl, client_addr
FROM pg_stat_ssl
JOIN pg_stat_activity USING (pid);
"

# FIN CONFIGURATION REPLICATION BANCAIRE CHIFFREE
# ==========================================================
