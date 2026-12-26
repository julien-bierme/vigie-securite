# Vigie Sécurité RSS (`vigie-securite`)

![Architecture](https://img.shields.io/badge/Architecture-Docs--as--Code%20%7C%20SSOT-0f62fe)
![Securite](https://img.shields.io/badge/Securite-Zero--Trust%20%7C%20Fail--Closed-198038)
![Stack](https://img.shields.io/badge/Stack-Bash%20%7C%20Ansible%20%7C%20Forgejo%20CI-393939)
![Licence](https://img.shields.io/badge/Licence-MIT-blue)

Agrégateur quotidien 100 % statique de flux RSS cybersécurité écrit en Bash pur. Il collecte des bulletins d'alertes (CERT-FR, CISA, Cyberveille e-Santé, flux éditeurs), filtre les entrées selon une liste de mots-clés personnalisable, nettoie les entités HTML/CDATA et génère une page HTML autonome prête à être servie par un serveur web statique (Nginx, Caddy, Apache) ou envoyée par courriel via `msmtp`.

==🔴**Démo journalière**== : **[Lien d'une page journalière sur mon site vitrine](https://link.infini.fr/vigie)**

---

## 1. Présentation et fonctionnalités

* **Zéro base de données, zéro backend dynamique :** uniquement Bash + outils POSIX/GNU standards.
* **Filtrage ciblé par mots-clés (y compris multi-mots) :** seuls les articles correspondant à vos technologies (`rss2html.args`) sont retenus.
* **Nettoyage HTML/UTF-8 strict :** décodage des entités numériques et nommées (`&#233;`, `&#x27;`, `&rsquo;`, etc.), suppression des balises `<img>` intrusives et prise en charge de `pubDate` et `dc:date`.
* **Compatible environnements cloud restreints :** test de connectivité en HTTPS (`curl`) plutôt qu'en ICMP (`ping`).
* **Exécution confinée Zero-Trust :** conçu pour tourner sous un utilisateur système sans privilèges (`webjobs`) via un service et un timer `systemd` (`ProtectSystem=strict`, écriture limitée au seul fichier HTML publié).
* **Notification courriel optionnelle :** envoi MIME UTF-8 via `msmtp` désactivé par défaut (`ACTIVER_MAIL=0`).

---

## 2. Architecture technique

```text
Flux RSS publics (HTTPS)
        │
        ▼
[systemd timer 23:00] ──► webjob-vigie.service (User=webjobs, ProtectSystem=strict)
                               │
         ┌─────────────────────┴──────────────────────┐
         ▼ (lecture seule : 0750/0640)                ▼ (écriture : webjobs)
/opt/web-scripts/vigie-securite/             /var/lib/webjobs/vigie-securite/
├── rss2html.bash                            ├── rss2html.temp
├── rss2html.conf                            └── rss2html.html
├── rss2html.lien                                     │
└── rss2html.args                                     ▼ (copie en place : 0640 webjobs:www-data)
                                             /var/www/html/rss2html.html
                                                      │
                                                      ▼ (lecture seule)
                                             Serveur web statique (Nginx / Caddy)
```

## 3. Prérequis

- Système Linux avec `systemd` (testé sur Debian 12/13 et Ubuntu 24.04/26.04 LTS).
    
- Paquets système : `bash`, `curl`, `wget`, `gawk`, `sed`, `grep`, `coreutils`, `locales`.
    
- Locale `fr_FR.UTF-8` générée (utilisée pour le formatage des dates dans le rapport HTML).
    
- Un serveur web statique (Nginx recommandé, utilisateur `www-data`).
    
- _(Optionnel)_ `msmtp` configuré si vous activez l'envoi par courriel (`ACTIVER_MAIL=1`).
    

Installation des dépendances sur Debian / Ubuntu :

```bash
sudo apt update sudo apt install -y curl wget gawk locales sudo locale-gen fr_FR.UTF-8
```

## 4. Installation pas à pas

### Étape 1 — Cloner le dépôt

```bash
git clone [https://github.com/](https://github.com/)<votre-compte>/vigie-securite.git
cd vigie-securite
```

### Étape 2 — Créer l'utilisateur de service et l'arborescence

``` bash
sudo useradd --system --no-create-home --shell /usr/sbin/nologin webjobs
sudo mkdir -p /opt/web-scripts/vigie-securite /var/lib/webjobs/vigie-securite /var/www/html
```

### Étape 3 — Déployer le script et les fichiers de configuration

```bash
sudo cp src/rss2html.bash /opt/web-scripts/vigie-securite/
sudo cp src/rss2html.conf.example /opt/web-scripts/vigie-securite/rss2html.conf
sudo cp src/rss2html.lien.example /opt/web-scripts/vigie-securite/rss2html.lien
sudo cp src/rss2html.args.example /opt/web-scripts/vigie-securite/rss2html.args
```

### Étape 4 — Initialiser le fichier HTML cible et appliquer les permissions strictes

> **Important :** le fichier HTML cible doit exister **avant** le premier démarrage du service `systemd`, faute de quoi le montage `ReadWritePaths=` échoue en `status=226/NAMESPACE`.

```bash
# 1. Scripts et configurations (lecture/execution seule pour webjobs)
sudo chown -R root:webjobs /opt/web-scripts/vigie-securite
sudo chmod 0750 /opt/web-scripts/vigie-securite /opt/web-scripts/vigie-securite/rss2html.bash
sudo chmod 0640 /opt/web-scripts/vigie-securite/rss2html.conf \
                /opt/web-scripts/vigie-securite/rss2html.lien \
                /opt/web-scripts/vigie-securite/rss2html.args

# 2. Repertoire de travail interne
sudo chown -R webjobs:webjobs /var/lib/webjobs/vigie-securite
sudo chmod 0750 /var/lib/webjobs/vigie-securite

# 3. Fichier web publie (ecriture webjobs, lecture seule serveur web www-data)
sudo touch /var/www/html/rss2html.html
sudo chown webjobs:www-data /var/www/html/rss2html.html
sudo chmod 0640 /var/www/html/rss2html.html
```

### Étape 5 — Installer et activer les unités `systemd`

Adaptez `ReadWritePaths=` dans `webjob-vigie.service` si votre racine web diffère de `/var/www/html`.

```bash
sudo cp systemd/webjob-vigie.service.example /etc/systemd/system/webjob-vigie.service
sudo cp systemd/webjob-vigie.timer /etc/systemd/system/webjob-vigie.timer
sudo systemctl daemon-reload
sudo systemctl enable --now webjob-vigie.timer
```

#### Installation alternative via crontab

Alternativement, il est possible de copier l'intégralité des fichiers (hors webjob-vigie.service et webjob-vigie.timer) dans le dossier de votre choix et cofigurer l'automatisme via un crontab sur l'utilisateur de votre choix :

``` bash
crontab -e -u USER

# Puis copier les lignes suivante

# m h  dom mon dow   command
SHELL=/bin/bash
00 23 * * * /chemin/vers/rss2html.bash > /chemin/vers/log_rss.txt
59 23 * * * cp -f /chemin/vers/rss2html.html /var/www/html/
```
## 6. Configuration

Éditez `/opt/web-scripts/vigie-securite/rss2html.conf` :

|**Variable**|**Description**|**Valeur par défaut**|
|---|---|---|
|`DOSSIER_CONF`|Dossier contenant `.lien` et `.args`|`/opt/web-scripts/vigie-securite`|
|`DOSSIER_DATA`|Dossier de travail temporaire et rapport brut|`/var/lib/webjobs/vigie-securite`|
|`DOSSIER_WEB`|Racine web de publication|`/var/www/html`|
|`FICHIER_WEB`|Chemin complet du fichier HTML publié|`$DOSSIER_WEB/rss2html.html`|
|`DECALAGE_DATE_TITRE`|Décalage passé à `date -d` pour le titre HTML|`tomorrow`|
|`URL_TEST_RESEAU`|URL HTTPS testée avant collecte|`https://www.cert.ssi.gouv.fr`|
|`URL_ESANTE`|Flux Cyberveille e-Santé (parsing dédié)|`https://cyberveille.esante.gouv.fr/...`|
|`TIMEOUT_WGET` / `TIMEOUT_CURL`|Délais réseau en secondes|`10` / `60`|
|`ACTIVER_MAIL`|Active l'envoi MIME via `msmtp` (`0` ou `1`)|`0`|
|`EMAIL_EXPEDITEUR` / `EMAIL_DESTINATAIRE`|Adresses SMTP si `ACTIVER_MAIL=1`|`alerts@example.com`|
|`SUJET_MAIL`|Sujet du courriel généré|`Vigie securite`|

- **Ajouter des flux RSS :** ajoutez une URL par ligne dans `/opt/web-scripts/vigie-securite/rss2html.lien`.
    
- **Personnaliser les mots-clés :** ajoutez un mot ou une expression par ligne dans `/opt/web-scripts/vigie-securite/rss2html.args`.
    

## 6. Exploitation, vérification et dépannage

### Commandes courantes

```bash
# Verifier la syntaxe du script et afficher l'aide / version
bash -n /opt/web-scripts/vigie-securite/rss2html.bash
/opt/web-scripts/vigie-securite/rss2html.bash --help
/opt/web-scripts/vigie-securite/rss2html.bash --version

# Lancer une collecte manuelle de test
sudo systemctl start webjob-vigie.service

# Consulter les journaux d'execution
journalctl -u webjob-vigie.service -n 50 --no-pager

# Verifier la planification du timer
systemctl list-timers webjob-vigie.timer --no-pager
```

### Codes de sortie (`sysexits.h`)

- `0` (`EX_OK`) : exécution et publication réussies.
- `64` (`EX_USAGE`) : argument CLI invalide.
- `66` (`EX_NOINPUT`) : fichier `.conf`, `.lien` ou `.args` manquant.
- `69` (`EX_UNAVAILABLE`) : pas d'accès réseau/DNS vers `URL_TEST_RESEAU`.
- `74` (`EX_IOERR`) : erreur d'écriture dans `DOSSIER_DATA` ou de copie vers `FICHIER_WEB`.

### Dépannage fréquent

- **`status=226/NAMESPACE` :** créez le fichier cible (`sudo touch /var/www/html/rss2html.html && sudo chown webjobs:www-data ...`) puis relancez `sudo systemctl daemon-reload`.

- **`status=203/EXEC` :** vérifiez que le service utilise bien `Group=webjobs` et `SupplementaryGroups=www-data` (et non `Group=www-data` seul, qui empêche de traverser `/opt/web-scripts/`).

- **`[ERREUR] Pas d'acces a Internet` (`status=69`) :** vérifiez le pare-feu sortant (TCP `443` et résolution DNS UDP/TCP `53` pour `systemd-resolved`).


## 7. Sécurité et Licence

- Pour signaler une vulnérabilité, consultez [SECURITY.md](SECURITY.md).

- Historique des versions dans [CHANGELOG.md](CHANGELOG.md).

- Distribué sous licence **MIT** — voir [LICENSE](https://www.google.com/search?q=LICENSE).
