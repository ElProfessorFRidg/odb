"""Imprime le fichier Compose du labo, avec le serveur dedans. Les clés restent dans Coolify, jamais ici."""
from pathlib import Path
ici = Path(__file__).parent
# « $$ » : Compose remplace les « $ » seuls. Dans ces expressions régulières, les deux écritures disent la même chose.
code = (ici / "serveur.mjs").read_text().replace("$", "$$")
print("""services:
  labo:
    image: 'node:22-alpine'
    user: node
    command: ['node', '/app/serveur.mjs']
    restart: unless-stopped
    read_only: true
    cap_drop: [ALL]
    security_opt: ['no-new-privileges:true']
    mem_limit: 128m
    pids_limit: 64
    environment:
      - SERVICE_FQDN_LABO_3000
      - CLE_APP=${SERVICE_PASSWORD_64_APP}
      - CLE_EDITION=${SERVICE_PASSWORD_64_EDITION}
      - LABO_PORT=3000
      - LABO_DOSSIER=/home/node
    volumes:
      - 'labo-donnees:/home/node'
      - type: bind
        source: ./serveur.mjs
        target: /app/serveur.mjs
        read_only: true
        content: |
""" + "".join("          " + l + "\n" if l else "\n" for l in code.splitlines()) + """    healthcheck:
      test: ['CMD', 'wget', '-q', '-O', '/dev/null', 'http://127.0.0.1:3000/sante']
      interval: 60s
      timeout: 5s
      retries: 3
volumes:
  labo-donnees: {}""")
