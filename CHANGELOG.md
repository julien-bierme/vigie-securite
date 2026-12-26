#### `CHANGELOG.md` (`linux/vigie-securite/CHANGELOG.md`)
```markdown
# Changelog

Toutes les modifications notables de `vigie-securite` sont documentées dans ce fichier.

## [2.0.0] - 2026-12-26

### Ajouté
* Externalisation complète de la configuration dans `rss2html.conf` (modèle `rss2html.conf.example`).
* Publication web intégrée (`FN_PUBLIER_WEB`) remplaçant le cron de copie séparé.
* Support des mots-clés multi-mots, des balises `dc:date` et du flux Cyberveille e-Santé.
* Modèles d'unités `systemd` confinées (`webjob-vigie.service.example` et `webjob-vigie.timer`).
* Interface CLI standardisée (`-h`/`--help`, `-v`/`--version`) et codes de retour `sysexits.h`.

### Modifié
* Remplacement du test réseau ICMP (`ping`) par une sonde HTTPS (`curl`).
* Remplacement de `sendmail` par `msmtp` en mode optionnel (`ACTIVER_MAIL=0` par défaut).
* Encodage 100 % ASCII du script avec séquences hexadécimales UTF-8 dans `sed`.
