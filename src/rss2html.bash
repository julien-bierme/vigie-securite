#!/bin/bash
#
# Auteur       : Julien Bierme
# Fichier      : rss2html.bash
# Description  : Genere un rapport HTML de vigie securite depuis des flux RSS.
# Usage        : rss2html.bash [-h] [-v]
# Dependances  : bash, curl, wget, awk, sed, grep, date, cp, readlink, dirname
#
################################################################################

# ------------------------------------ #
#    DEBUT      rss2html               #
# ------------------------------------ #

# Dependances #

SCRIPT_CHEMIN=$(readlink -f "$0")
SCRIPT_DIR=$(dirname "$SCRIPT_CHEMIN")
FICHIER_CONF="$SCRIPT_DIR/rss2html.conf"

if [ -f "$FICHIER_CONF" ]
then
  source "$FICHIER_CONF"
fi

# ---------------------------------------------------------------------------- #
# Initialisation                                                               #
# ---------------------------------------------------------------------------- #

NOM_SCRIPT="rss2html"
VERSION_SCRIPT="2.0.0"

# Codes retour conformes a sysexits.h
EX_OK=0
EX_USAGE=64
EX_NOINPUT=66
EX_UNAVAILABLE=69
EX_IOERR=74

# Locale francaise pour le rendu des dates HTML
export LC_ALL=fr_FR.UTF-8
export LANG=fr_FR.UTF-8
export LC_TIME=fr_FR.UTF-8

NB_JOUR=""
TODAY=""
J_1=""
DATE_TITRE=""
DATE_HEURE=""
VERIF_LIEN=0
OLD_IFS=""

LINK=""
FORM1=""
FORM2=""
FORM3=""
LIGNE=""
DATE=""
FORMATTED_DATE=""
TITRE=""
DESCR=""
HTTP=""
ARG=""

# ---------------------------------------------------------------------------- #
# Fonctions                                                                    #
# ---------------------------------------------------------------------------- #

# @description Affiche l'aide du script.
# @arg Aucun.
# @stdout Texte d'aide.
# @exitcode 0 Toujours.
# @example FN_AIDE
FN_AIDE()
{
  echo "Usage : $NOM_SCRIPT [-h] [-v]"
  echo "  -h, --help     Affiche cette aide."
  echo "  -v, --version  Affiche la version du script."
}

# @description Affiche une erreur horodatee sur stderr et quitte le script.
# @arg $1 int Code de sortie sysexits.
# @arg $2 string Message d'erreur.
# @stdout Aucun.
# @exitcode $1 Code transmis.
# @example FN_ANOMALIE $EX_NOINPUT "Fichier introuvable"
FN_ANOMALIE()
{
  DATE_HEURE=$(date +"%Y-%m-%d %H:%M:%S")
  echo "[ERREUR] $2" >&2
  echo "Fin anormale du script." >&2
  echo "*****$DATE_HEURE*****" >&2
  exit $1
}

# @description Formate le rapport HTML en message MIME pour envoi SMTP.
# @arg $1 string Adresse destinataire.
# @arg $2 string Chemin du fichier HTML.
# @arg $3 string Sujet du message.
# @stdout Flux MIME pret pour msmtp.
# @exitcode 0 Toujours.
# @example FN_ENVOYER_MAIL "$EMAIL_DESTINATAIRE" "$RESULT" "$SUJET_MAIL"
FN_ENVOYER_MAIL()
{
  echo "From: $EMAIL_EXPEDITEUR"
  echo "To: $1"
  echo "MIME-Version: 1.0"
  echo "Subject: $3"
  echo 'Content-Type: text/html; charset="UTF-8"'
  echo "Content-Transfer-Encoding: 8bit"
  echo "Content-Disposition: inline"
  echo ""
  cat "$2"
}

# @description Verifie les fichiers requis et la connectivite HTTPS.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Si tous les prerequis sont valides.
# @exitcode 66 Si un fichier de configuration manque.
# @exitcode 69 Si Internet est inaccessible.
# @exitcode 74 Si les fichiers de travail ne sont pas creables.
# @example FN_VERIFIER_PREREQUIS
FN_VERIFIER_PREREQUIS()
{
  if [ ! -f "$FICRSS" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Le fichier $FICRSS n'existe pas."
  fi

  if [ ! -f "$ARGS" ]
  then
    FN_ANOMALIE $EX_NOINPUT "Le fichier $ARGS n'existe pas."
  fi

  if ! echo "" > "$TEMP"
  then
    FN_ANOMALIE $EX_IOERR "Impossible de creer le fichier temporaire $TEMP."
  fi

  if ! touch "$RESULT"
  then
    FN_ANOMALIE $EX_IOERR "Impossible de creer le fichier resultat $RESULT."
  fi

  # Test HTTPS au lieu d'ICMP car le NSG OCI bloque le ping sortant
  if ! curl -s --head --max-time $TIMEOUT_WGET "$URL_TEST_RESEAU" > /dev/null
  then
    FN_ANOMALIE $EX_UNAVAILABLE "Pas d'acces a Internet."
  fi
}

# @description Initialise les bornes temporelles (J-1 ou vendredi precedent).
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_CALCULER_DATES
FN_CALCULER_DATES()
{
  NB_JOUR=$(date +%u)
  TODAY=$(date +%s)

  if [ "$NB_JOUR" -eq 1 ]
  then
    J_1=$(date -d "last friday" +%s)
  else
    J_1=$(date -d "yesterday" +%s)
  fi

  if [ -n "$DECALAGE_DATE_TITRE" ]
  then
    DATE_TITRE=$(date -d "$DECALAGE_DATE_TITRE" +"%A %d %B %G")
  else
    DATE_TITRE=$(date +"%A %d %B %G")
  fi
}


# @description Nettoie une description RSS en conservant uniquement les liens.
# @arg Entree standard : description HTML.
# @stdout Description HTML nettoyee.
# @exitcode 0 Toujours.
# @example echo "$DESCR" | FN_NETTOYER_DESCRIPTION
FN_NETTOYER_DESCRIPTION()
{
  python3 -c '
import sys
import re
import html
from html.parser import HTMLParser
from urllib.parse import urlsplit

class NettoyeurHTML(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.RESULTAT = []
        self.LIENS = []

    def handle_starttag(self, tag, attrs):
        if tag in ("p", "div", "br", "li"):
            self.RESULTAT.append(" ")

        if tag == "a":
            ATTRS = dict(attrs)
            HREF = ATTRS.get("href", "")
            SCHEME = urlsplit(HREF).scheme.lower()

            VALIDE = SCHEME in ("http", "https", "mailto")

            self.LIENS.append(VALIDE)

            if VALIDE:
                self.RESULTAT.append(
                    "<a href=\"" + html.escape(HREF, quote=True) + "\">"
                )

    def handle_endtag(self, tag):
        if tag in ("p", "div", "li"):
            self.RESULTAT.append(" ")

        if tag == "a" and self.LIENS:
            if self.LIENS.pop():
                self.RESULTAT.append("</a>")

    def handle_data(self, data):
        self.RESULTAT.append(html.escape(data, quote=False))

    def handle_entityref(self, name):
        self.RESULTAT.append(html.escape(
            html.unescape("&" + name + ";"), quote=False
        ))

    def handle_charref(self, name):
        self.RESULTAT.append(html.escape(
            html.unescape("&#" + name + ";"), quote=False
        ))

CONTENU = html.unescape(sys.stdin.read())

PARSER = NettoyeurHTML()
PARSER.feed(CONTENU)
PARSER.close()

RESULTAT = "".join(PARSER.RESULTAT)
RESULTAT = re.sub(r"\s+", " ", RESULTAT).strip()

print(RESULTAT)
'
}


# @description Ecrit l'en-tete HTML et les styles CSS du rapport.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_INIT_HTML
FN_INIT_HTML()
{
  {
    echo '<!DOCTYPE html>'
    echo '<html lang="fr">'
    echo '<head>'
    echo '  <meta charset="UTF-8">'
    echo '  <title>Vigie Securite - Analyse de flux RSS</title>'
    echo '  <link rel="icon" type="image/png" href="favicon.png">'
    echo '  <style>'
    echo '    header {'
    echo '      background-color: #e6f2e9;'
    echo '      color: #333;'
    echo '      padding: 15px;'
    echo '      text-align: center;'
    echo '      border-radius: 15px;'
    echo '    }'
    echo '    header h1 {'
    echo '      font-size: 28px;'
    echo '      color: #006600;'
    echo '      font-weight: bold;'
    echo '      margin-bottom: 10px;'
    echo '    }'
    echo '    body {'
    echo '      font-family: Arial, sans-serif;'
    echo '      margin: 20px;'
    echo '      background-color: #f8f8f8;'
    echo '    }'
    echo '    thead {'
    echo '      background-color: #e6f2d5;'
    echo '    }'
    echo '    table {'
    echo '      width: 100%;'
    echo '      border-collapse: collapse;'
    echo '      color: #555;'
    echo '      border-radius: 15px;'
    echo '    }'
    echo '    th, td {'
    echo '      border: 2px solid #ddd;'
    echo '      padding: 10px;'
    echo '    }'
    echo '    .title {'
    echo '      color: #555;'
    echo '      font-size: 20px;'
    echo '      font-weight: bold;'
    echo '      text-decoration: none;'
    echo '      padding: 10px;'
    echo '      border-radius: 5px;'
    echo '    }'
    echo '    .date {'
    echo '      color: #888;'
    echo '      font-size: 12px;'
    echo '      font-style: italic;'
    echo '    }'
    echo '    .description {'
    echo '      color: #888;'
    echo '    }'
    echo '    .link:hover {'
    echo '      background-color: #e0e0e0;'
    echo '      text-decoration: none;'
    echo '    }'
    echo '    a {'
    echo '      color: inherit;'
    echo '      text-decoration: none;'
    echo '    }'
    echo '    a:hover {'
    echo '      color: black;'
    echo '      text-decoration: underline;'
    echo '    }'
    echo '  </style>'
    echo '</head>'
    echo '<body>'
    echo '  <header>'
    echo '    <h1>Vigie Securite - Analyse de flux RSS</h1>'
    echo '  </header>'
    echo '  <br><br><br><br>'
    echo '  <table>'
    echo '    <thead>'
    echo '      <tr>'
    echo "        <th>Articles trouves pour le $DATE_TITRE</th>"
    echo '      </tr>'
    echo '    </thead>'
    echo '    <tbody>'
  } > "$RESULT"
}

# @description Ajoute une entree d'article dans le tableau HTML.
# @arg Aucun (utilise HTTP, TITRE, FORMATTED_DATE et DESCR).
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_AJOUTER_ARTICLE_HTML
FN_AJOUTER_ARTICLE_HTML()
{
  {
    echo '      <tr>'
    echo '        <td class="link">'
    echo "          <a href=\"$HTTP\"><h3 class=\"title\">$TITRE</h3></a>"
    echo "          <p class=\"date\">$FORMATTED_DATE</p>"
    echo "          <p class=\"description\">$DESCR</p>"
    echo '        </td>'
    echo '      </tr>'
  } >> "$RESULT"
}

# @description Telecharge et filtre les articles de tous les flux RSS.
# @arg Aucun.
# @stdout Journal des flux telecharges et articles retenus.
# @exitcode 0 Toujours.
# @example FN_TRAITER_FLUX
FN_TRAITER_FLUX()
{
  for LINK in $(cat "$FICRSS")
  do
    echo "Telechargement de : $LINK"

    wget --timeout=$TIMEOUT_WGET --tries=1 -q --spider "$LINK"
    VERIF_LIEN=$?
    if [ $VERIF_LIEN -ne 0 ] && [ $VERIF_LIEN -ne 8 ]
    then
      echo "Impossible de se connecter."
      continue
    fi

    if ! curl --max-time $TIMEOUT_CURL --fail -s "$LINK" > "$TEMP"
    then
      echo "Impossible de telecharger la page."
      continue
    fi

    if ! grep -q "<item" "$TEMP"
    then
      echo "Impossible de trouver des articles."
      continue
    fi

    # Mise en forme a un article par ligne
    FORM1=$(awk '{printf "%s", $0}' "$TEMP")
    FORM2=$(echo "$FORM1" | grep -o '<item.*</item>')
    FORM3=$(echo "$FORM2" | awk '{gsub(/<item/, "\n<item"); print}')

    while IFS= read -r LIGNE
    do
      if [ -z "$LIGNE" ]
      then
        continue
      fi

      # Prise en charge des balises dc:date
      LIGNE="${LIGNE//dc:date/pubDate}"

      DATE=$(echo "$LIGNE" | grep -Eo '<pubDate>.*</pubDate>' \
        | head -n 1 | sed 's/<pubDate>//g; s/<\/pubDate>//g')

      DATE=$(echo "$DATE" | awk -F'GMT' '{print $1}')
      DATE=$(echo "$DATE" | awk -F'-' '{print $1}')
      DATE=$(echo "$DATE" | awk -F'&' '{print $1}')

      # Cas special pour le flux eSante dont la date est dans l'URL
      if [ "$LINK" = "$URL_ESANTE" ]
      then
        DATE=$(echo "$LIGNE" | grep -Eo '<link>.*</link>' \
          | head -n 1 | sed 's/<link>//g; s/<\/link>//g')
        DATE=$(echo "$DATE" | awk -F'-' '{print $(NF-2) "-" $(NF-1) "-" $NF}')
      fi

      if [ -z "$DATE" ]
      then
        continue
      fi

      FORMATTED_DATE=$(date -d "$DATE" +%s 2>/dev/null)
      if [ -z "$FORMATTED_DATE" ]
      then
        continue
      fi

      if [ $FORMATTED_DATE -lt $J_1 ] || [ $FORMATTED_DATE -gt $TODAY ]
      then
        continue
      fi

      TITRE=$(echo "$LIGNE" | grep -Eo '<title>.*</title>' \
        | head -n 1 | sed 's/<title>//g; s/<\/title>//g')

      OLD_IFS="$IFS"
      IFS=$'\n'
      for ARG in $(cat "$ARGS")
      do
        if [ -z "$ARG" ]
        then
          continue
        fi

        if echo "$TITRE" | grep -iqw "$ARG"
        then
	         DESCR=$(echo "$LIGNE" | grep -Eo '<description>.*</description>' \
            | head -n 1 | sed 's/<description>//g; s/<\/description>//g')
          DESCR=$(echo "$DESCR" | FN_NETTOYER_DESCRIPTION)
          HTTP=$(echo "$LIGNE" | grep -Eo '<link>.*</link>' \
            | head -n 1 | sed 's/<link>//g; s/<\/link>//g')
          FORMATTED_DATE=$(date -d "$DATE" +"%d/%m/%Y")

          echo "$TITRE"
          echo " $DESCR"
          echo " $HTTP"
          echo " $FORMATTED_DATE"
          echo "--------------"

          FN_AJOUTER_ARTICLE_HTML
          break
        fi
      done
      IFS="$OLD_IFS"
    done <<< "$FORM3"
  done
}

# @description Cloture le HTML et nettoie CDATA, images et entites HTML.
# @arg Aucun.
# @stdout Aucun.
# @exitcode 0 Toujours.
# @example FN_FINALISER_HTML
FN_FINALISER_HTML()
{
  {
    echo '    </tbody>'
    echo '  </table>'
    echo '</body>'
    echo '</html>'
  } >> "$RESULT"

  # Sequences hex UTF-8 utilisees pour garder le script 100 pourcent ASCII
  #sed -i 's/&\?eacute;/é/g' $RESULT
  #sed -i 's/&\?egrave;/è/g' $RESULT
  #sed -i 's/&\?ecirc;/ê/g' $RESULT
  #sed -i 's/&\?euml;/ë/g' $RESULT
  #sed -i 's/&\?agrave;/à/g' $RESULT
  #sed -i 's/&\?acirc;/â/g' $RESULT
  #sed -i 's/&\?auml;/ä/g' $RESULT
  #sed -i 's/&\?ccedil;/ç/g' $RESULT
  #sed -i 's/&\?icirc;/î/g' $RESULT
  #sed -i 's/&\?iuml;/ï/g' $RESULT
  #sed -i 's/&\?ocirc;/ô/g' $RESULT
  #sed -i 's/&\?ouml;/ö/g' $RESULT
  #sed -i 's/&\?ugrave;/ù/g' $RESULT
  #sed -i 's/&\?ucirc;/û/g' $RESULT
  #sed -i 's/&\?uuml;/ü/g' $RESULT
  #sed -i 's/&\?oelig;/./g' $RESULT
  #sed -i 's/&\?OElig;/./g' $RESULT
  #sed -i 's/&\?aelig;/æ/g' $RESULT
  #sed -i 's/&\?AElig;/Æ/g' $RESULT
  #sed -i 's/&\?yuml;/ÿ/g' $RESULT
  #sed -i 's/&\?Eacute;/É/g' $RESULT
  #sed -i 's/&\?Egrave;/È/g' $RESULT
  #sed -i 's/&\?Ecirc;/Ê/g' $RESULT
  #sed -i 's/&\?Euml;/Ë/g' $RESULT
  #sed -i 's/&\?Agrave;/À/g' $RESULT
  #sed -i 's/&\?Acirc;/Â/g' $RESULT
  #sed -i 's/&\?Auml;/Ä/g' $RESULT
  #sed -i 's/&\?Ccedil;/Ç/g' $RESULT
  #sed -i 's/&\?Icirc;/Î/g' $RESULT
  #sed -i 's/&\?Iuml;/Ï/g' $RESULT
  #sed -i 's/&\?Ocirc;/Ô/g' $RESULT
  #sed -i 's/&\?Ouml;/Ö/g' $RESULT
  #sed -i 's/&\?Ugrave;/Ù/g' $RESULT
  #sed -i 's/&\?Ucirc;/Û/g' $RESULT
  #sed -i 's/&\?Uuml;/Ü/g' $RESULT
  #sed -i 's/&\?amp;/\&/g' $RESULT
  #sed -i 's/&\?#233;/é/g' $RESULT
  #sed -i 's/&\?#224;/à/g' $RESULT
  #sed -i 's/&\?#160;/ /g' $RESULT
  #sed -i 's/&\?#8211;/ /g' $RESULT
  #sed -i 's/&\?#60;/</g' $RESULT
  #sed -i 's/&\?#234;/ê/g' $RESULT
  #sed -i 's/&\?#62;/>/g' $RESULT
  #sed -i 's/&\?#171;/"/g' $RESULT
  #sed -i 's/&\?#244;/"/g' $RESULT
  #sed -i 's/&\?#44;/,/g' $RESULT
  #sed -i 's/&\?#232;/è/g' $RESULT
  #sed -i 's/&\?#038;/ /g' $RESULT
  #sed -i 's/&\?#x2f;/\//g' $RESULT
  #sed -i 's/&\?#8230;/.../g' $RESULT
  #sed -i 's/&\?quot;/"/g' $RESULT
  #sed -i "s/\(&\?\)apos;/\'/g" $RESULT
  #sed -i "s/\(&\?\)#x27;/\'/g" $RESULT
  #sed -i "s/\(&\?\)#39;/\'/g" $RESULT
  #sed -i "s/\(&\?\)#8217;/\'/g" $RESULT
  #sed -i "s/\(&\?\)#8220;//g" $RESULT
  #sed -i "s/\(&\?\)#8221;//g" $RESULT
  #sed -i "s/\(&\?\)#8216;/\'/g" $RESULT
  #sed -i "s/\(&\?\)rsquo;/\'/g" $RESULT
  #sed -i 's/&\?lt;/</g' $RESULT
  #sed -i 's/&\?gt;/>/g' $RESULT
  #sed -i 's/&//g' $RESULT
  #sed -i 's/<img[^>]*>//g' $RESULT
  #sed -i 's/<!\[CDATA\[//g' $RESULT
  #sed -i 's/\]\]>//g' $RESULT

  # Nettoyage des contenus RSS
  sed -i \
    -e 's/<img[^>]*>//g' \
    -e 's/<!\[CDATA\[//g' \
    -e 's/\]\]>//g' \
    -e 's/arXiv[^>]*Abstract://g' \
    "$RESULT"

#  sed -i \
#    -e 's/<!\[CDATA\[//g' \
#    -e 's/]]>//g' \
#    -e 's/<img[^>]*>//g' \
#    -e 's/&\?eacute;/\xc3\xa9/g' \
#    -e 's/&\?egrave;/\xc3\xa8/g' \
#    -e 's/&\?ecirc;/\xc3\xaa/g' \
#    -e 's/&\?euml;/\xc3\xab/g' \
#    -e 's/&\?agrave;/\xc3\xa0/g' \
#    -e 's/&\?acirc;/\xc3\xa2/g' \
#    -e 's/&\?auml;/\xc3\xa4/g' \
#    -e 's/&\?ccedil;/\xc3\xa7/g' \
#    -e 's/&\?icirc;/\xc3\xae/g' \
#    -e 's/&\?iuml;/\xc3\xaf/g' \
#    -e 's/&\?ocirc;/\xc3\xb4/g' \
#    -e 's/&\?ouml;/\xc3\xb6/g' \
#    -e 's/&\?ugrave;/\xc3\xb9/g' \
#    -e 's/&\?ucirc;/\xc3\xbb/g' \
#    -e 's/&\?uuml;/\xc3\xbc/g' \
#    -e 's/&\?oelig;/\xc5\x93/g' \
#    -e 's/&\?OElig;/\xc5\x92/g' \
#    -e 's/&\?aelig;/\xc3\xa6/g' \
#    -e 's/&\?AElig;/\xc3\x86/g' \
#    -e 's/&\?yuml;/\xc3\xbf/g' \
#    -e 's/&\?Eacute;/\xc3\x89/g' \
#    -e 's/&\?Egrave;/\xc3\x88/g' \
#    -e 's/&\?Ecirc;/\xc3\x8a/g' \
#    -e 's/&\?Euml;/\xc3\x8b/g' \
#    -e 's/&\?Agrave;/\xc3\x80/g' \
#    -e 's/&\?Acirc;/\xc3\x82/g' \
#    -e 's/&\?Auml;/\xc3\x84/g' \
#    -e 's/&\?Ccedil;/\xc3\x87/g' \
#    -e 's/&\?Icirc;/\xc3\x8e/g' \
#    -e 's/&\?Iuml;/\xc3\x8f/g' \
#    -e 's/&\?Ocirc;/\xc3\x94/g' \
#    -e 's/&\?Ouml;/\xc3\x96/g' \
#    -e 's/&\?Ugrave;/\xc3\x99/g' \
#    -e 's/&\?Ucirc;/\xc3\x9b/g' \
#    -e 's/&\?Uuml;/\xc3\x9c/g' \
#    -e 's/&\?amp;/\&/g' \
#    -e 's/&\?#233;/\xc3\xa9/g' \
#    -e 's/&\?#224;/\xc3\xa0/g' \
#    -e 's/&\?#160;/ /g' \
#    -e 's/&\?#8211;/ /g' \
#    -e 's/&\?#60;/</g' \
#    -e 's/&\?#234;/\xc3\xaa/g' \
#    -e 's/&\?#62;/>/g' \
#    -e 's/&\?#171;/"/g' \
#    -e 's/&\?#244;/\xc3\xb4/g' \
#    -e 's/&\?#44;/,/g' \
#    -e 's/&\?#232;/\xc3\xa8/g' \
#    -e 's/&\?#038;/ /g' \
#    -e 's/&\?#x2f;/\//g' \
#    -e 's/&\?#8230;/.../g' \
#    -e 's/&\?quot;/"/g' \
#    -e "s/\(&\?\)apos;/'/g" \
#    -e "s/\(&\?\)#x27;/'/g" \
#    -e "s/\(&\?\)#39;/'/g" \
#    -e "s/\(&\?\)#8217;/'/g" \
#    -e 's/&\?#8220;//g' \
#    -e 's/&\?#8221;//g' \
#    -e "s/\(&\?\)#8216;/'/g" \
#    -e "s/\(&\?\)rsquo;/'/g" \
#    -e 's/&\?lt;/</g' \
#    -e 's/&\?gt;/>/g' \
#    -e 's/&//g' \
#    -e 's/<img[^>]*>//g' \
#    -e 's/arXiv[^>]*Abstract://g' \
#    "$RESULT"
}

# @description Copie le rapport HTML genere vers le repertoire web Nginx.
# @arg Aucun.
# @stdout Statut de la copie.
# @exitcode 0 Si la copie reussit.
# @exitcode 74 Si la copie echoue.
# @example FN_PUBLIER_WEB
FN_PUBLIER_WEB()
{
  echo "Copie du rapport HTML vers $FICHIER_WEB..."
  if cp -f "$RESULT" "$FICHIER_WEB"
  then
    echo "OK"
  else
    FN_ANOMALIE $EX_IOERR "Echec copie HTML vers $FICHIER_WEB."
  fi
}

# ---------------------------------------------------------------------------- #
# Traitement principal                                                         #
# ---------------------------------------------------------------------------- #

for ARG in "$@"
do
  if [ "$ARG" = "-h" ] || [ "$ARG" = "--help" ]
  then
    FN_AIDE
    exit $EX_OK
  fi
  if [ "$ARG" = "-v" ] || [ "$ARG" = "--version" ]
  then
    echo "$NOM_SCRIPT version $VERSION_SCRIPT"
    exit $EX_OK
  fi
  FN_ANOMALIE $EX_USAGE "Argument invalide : $ARG"
done

if [ ! -f "$FICHIER_CONF" ]
then
  FN_ANOMALIE $EX_NOINPUT "Configuration introuvable : $FICHIER_CONF"
fi

FN_VERIFIER_PREREQUIS
FN_CALCULER_DATES
FN_INIT_HTML
FN_TRAITER_FLUX
FN_FINALISER_HTML
FN_PUBLIER_WEB

if [ $ACTIVER_MAIL -eq 1 ]
then
  if [ -z "$EMAIL_DESTINATAIRE" ]
  then
    FN_ANOMALIE $EX_NOINPUT "La variable EMAIL_DESTINATAIRE est vide."
  fi
  FN_ENVOYER_MAIL "$EMAIL_DESTINATAIRE" "$RESULT" "$SUJET_MAIL" | msmtp -t
fi

rm -f "$TEMP"
exit $EX_OK

# ---------------------------------------------------------------------------- #
#                                    FIN                                       #
# ---------------------------------------------------------------------------- #
