# Enshrouded-Deb13

Serveur dédié Enshrouded sous Docker pour Debian 13, avec mises à jour, maintenance planifiée et contrôle de santé.

Le dépôt contient le [script d’installation](./install-enshrouded.sh). Il déploie un serveur de **4 joueurs** par défaut avec l’image communautaire `mornedhels/enshrouded-server:stable-proton`. Le jeu tourne dans un conteneur nommé `enshrouded`. Debian planifie la maintenance avec systemd et conserve les données du jeu dans `/srv/enshrouded/game`.

**Deux interruptions sont à prévoir.** À **02 h 34**, le conteneur est recréé même si des joueurs sont connectés. À partir de **03 h 15**, la maintenance Debian peut redémarrer toute la VM si un paquet le demande. Les horaires sont ceux de **Paris**.

## 1. Installer dans une VM Debian

Préparer une VM **Debian 13 amd64** avec systemd, un accès root, une résolution DNS fonctionnelle et un accès sortant aux dépôts Debian, à Docker Hub et à Steam. Prévoir de la place pour les fichiers du jeu, leur mise à jour et le monde. Dans Proxmox, ouvrir un terminal **dans la VM Debian**.

Depuis un poste ayant accès à ce dépôt privé, cloner le projet et transférer le script par SSH. Remplacer `utilisateur@IP_DE_LA_VM` par le compte SSH et l’adresse de la VM.

```bash
git clone https://github.com/NihyLix/Enshrouded-Deb13.git
cd Enshrouded-Deb13
scp install-enshrouded.sh utilisateur@IP_DE_LA_VM:~/
ssh utilisateur@IP_DE_LA_VM
```

Dans la VM, depuis le répertoire qui contient le fichier, lancer :

```bash
sudo bash ./install-enshrouded.sh
```

Si la session est déjà ouverte en root, utiliser `bash ./install-enshrouded.sh`. Toutes les commandes d’administration ci-dessous s’exécutent en root dans la VM.

### Ce que fait la première installation

1. Vérifie les droits root, la version de Debian et l’architecture. Si une dépendance manque, actualise les index APT et installe les paquets Debian `docker.io`, `docker-cli`, `docker-compose`, `python3`, `tzdata`, `logrotate`, `unattended-upgrades` et `reboot-notifier`.
2. Active et démarre Docker, puis vérifie la disponibilité de `docker compose`.
3. Crée le répertoire de données et, au premier lancement, le fichier `server.env`. Il génère un mot de passe aléatoire de 24 caractères hexadécimaux pour le rôle joueur `Friend`. Il génère également un mot de passe distinct de 32 caractères hexadécimaux pour `Admin`.
4. Écrit et valide la configuration Compose, installe la commande `enshrouded-admin`, configure APT et la rotation du journal, puis active les quatre minuteurs systemd.
5. Démarre le service Compose `game`. Le premier lancement nécessite le téléchargement de l’image et des fichiers du jeu. Une fois le conteneur lancé, le script attend jusqu’à environ 30 minutes que le serveur réponde à une requête Steam sur UDP/15637.

**Résultat attendu** dans le terminal ou le journal : `Serveur joignable en UDP/15637 (A2S_INFO)`, puis `Terminé`. Si l’attente expire, consulter les journaux avant de relancer l’installation.

## 2. Rejoindre la première partie

1. Sur la VM, afficher le nom du serveur et le mot de passe du rôle joueur. Cette commande affiche le mot de passe en clair dans le terminal.

   ```bash
   grep -E '^(SERVER_NAME|SERVER_ROLE_0_PASSWORD)=' /srv/enshrouded/server.env
   ```

2. Depuis un poste du LAN, ouvrir **Rejoindre** dans Enshrouded et rechercher le nom affiché, par défaut **Enshrouded Homelab**. Pour utiliser les favoris du navigateur de serveurs Steam, ajouter l’adresse de la VM avec le port `15637`, par exemple `192.168.1.50:15637`.
3. Laisser le mot de passe vide pour rejoindre en tant que `Guest`, ou saisir le mot de passe `Friend` pour rejoindre en tant qu’ami. Pour un accès depuis Internet, configurer sur le pare-feu la redirection et l’autorisation de **UDP/15637** vers la VM. Le script publie ce port sur la VM. Les règles du pare-feu amont restent à configurer par l’administrateur.

## 3. Configurer le serveur

Modifier **`/srv/enshrouded/server.env`**. Ce fichier contient les paramètres conservés lors d’une réinstallation.

| Paramètre | Valeur initiale | Effet |
|---|---|---|
| `SERVER_NAME` | `Enshrouded Homelab` | Nom visible dans la liste des serveurs |
| `SERVER_SLOT_COUNT` | `4` | Nombre de places |
| `SERVER_ROLE_0_NAME` | `Friend` | Nom du rôle joueur configuré |
| `SERVER_ROLE_0_PASSWORD` | Généré à l’installation | Mot de passe pour rejoindre avec ce rôle |
| `SERVER_ROLE_0_CAN_EDIT_WORLD` | `true` | Autorise la modification du monde |
| `SERVER_ROLE_0_CAN_ACCESS_INVENTORIES` | `true` | Autorise l’accès aux inventaires |
| `SERVER_ROLE_0_CAN_EDIT_BASE`, `SERVER_ROLE_0_CAN_EXTEND_BASE` | `true` | Autorisent la modification et l’extension des bases |
| `SERVER_ROLE_0_CAN_KICK_BAN` | `false` | Le rôle ne peut pas expulser ou bannir de joueurs |

### Rejoindre comme administrateur

Sur la VM, afficher le mot de passe administrateur avec un compte autorisé :

```bash
sudo cat /srv/enshrouded/admin.password
```

Saisir ce mot de passe en rejoignant la partie pour obtenir le rôle `Admin`. Il autorise l’accès aux coffres, les modifications du monde et des bases, l’extension des bases ainsi que l’expulsion et le bannissement de joueurs. Aucune place n’est réservée. Toute personne qui possède ce mot de passe bénéficie de ces droits.

Pour ajouter ce rôle à une installation existante, transférer le script à jour et relancer `sudo bash ./install-enshrouded.sh`. Docker peut déconnecter les joueurs lors de la recréation du conteneur. Le mot de passe est généré à la première installation de cette version et réutilisé aux exécutions suivantes. Si tu avais déjà défini manuellement un groupe nommé `Admin`, les paramètres administrateur du script s’appliquent à ce groupe.

### Accès invité sans mot de passe

Toute personne pouvant joindre le serveur peut entrer en laissant le mot de passe vide. Le rôle `Guest` permet de jouer et de modifier le monde hors des bases. Il interdit l’accès aux coffres des bases, la modification ou l’extension des bases et l’expulsion ou le bannissement de joueurs. Aucune place n’est réservée à ce rôle.

Sur une installation existante, relancer le script mis à jour en root. Il conserve `server.env`, le monde et le mot de passe `Friend`. Il génère `/srv/enshrouded/guest.env` et applique la configuration via Docker Compose. Cette opération peut déconnecter les joueurs. Si un rôle nommé `Guest` figure déjà dans `server.env`, les paramètres invités gérés par le script ont priorité pour ce rôle.

Pour vérifier le résultat dans le jeu, rejoindre une première fois sans mot de passe et essayer d’ouvrir un coffre de base. L’accès doit être refusé. Se reconnecter avec le mot de passe `Friend` pour vérifier que le même coffre est accessible.

### Passer à 6 ou 10 joueurs

Dans `/srv/enshrouded/server.env`, remplacer la ligne `SERVER_SLOT_COUNT=4` par `SERVER_SLOT_COUNT=6` pour six places ou `SERVER_SLOT_COUNT=10` pour dix places.

Pour appliquer une modification immédiatement, prévenir les joueurs puis exécuter `enshrouded-admin maintenance`. La recréation du conteneur recharge le fichier. Les modifications seront également prises en compte lors de la prochaine maintenance de 02 h 34.

### Personnaliser le gameplay

Sur la VM, ouvrir `sudoedit /srv/enshrouded/server.env`. Choisir un profil avec `SERVER_GS_PRESET` ou utiliser `Custom` et ajouter une ligne par réglage souhaité. Exemple pour doubler l’endurance et fixer la nuit à 10 minutes :

```ini
SERVER_GS_PRESET=Custom
SERVER_GS_PLAYER_STAMINA_FACTOR=2
SERVER_GS_NIGHT_TIME_DURATION=600000000000
```

Enregistrer puis attendre la maintenance de **02 h 34**, ou appliquer immédiatement avec `sudo /usr/local/sbin/enshrouded-admin maintenance`. Cette commande déconnecte les joueurs présents.

Les tableaux donnent les valeurs du profil standard et les bornes incluses documentées pour le serveur **1.0.0.0**. Respecter les majuscules des options et utiliser un point pour les décimales. Pour les multiplicateurs, `1` représente 100 %. Saisir les durées en nanosecondes entières (`1 minute = 60000000000`).

#### Difficulté

| Variable dans `server.env` | Défaut | Valeurs possibles | Effet en jeu |
|---|---|---|---|
| `SERVER_GS_PRESET` | `Default` | `Default`, `Relaxed`, `Hard`, `Survival`, `Custom` | Profil de difficulté. Choisir Custom pour régler les options individuellement. |

#### Personnage et survie

| Variable dans `server.env` | Défaut | Valeurs possibles | Effet en jeu |
|---|---|---|---|
| `SERVER_GS_PLAYER_HEALTH_FACTOR` | `1` | `0.25` à `4` | Santé maximale. |
| `SERVER_GS_PLAYER_MANA_FACTOR` | `1` | `0.25` à `4` | Mana maximal. |
| `SERVER_GS_PLAYER_STAMINA_FACTOR` | `1` | `0.25` à `4` | Endurance maximale. |
| `SERVER_GS_PLAYER_BODY_HEAT_FACTOR` | `1` | `0.5` à `2` | Réserve de chaleur avant l’hypothermie. Les repères du jeu sont 0.5, 1, 1.5 et 2. |
| `SERVER_GS_PLAYER_DIVING_TIME_FACTOR` | `1` | `0.5` à `2` | Réserve d’oxygène en plongée. |
| `SERVER_GS_ENABLE_DURABILITY` | `true` | `true`, `false` | Active l’usure des armes. |
| `SERVER_GS_ENABLE_STARVING_DEBUFF` | `false` | `true`, `false` | Active la famine et la perte de santé associée. |
| `SERVER_GS_FOOD_BUFF_DURATION_FACTOR` | `1` | `0.5` à `2` | Durée des bonus alimentaires. |
| `SERVER_GS_FROM_HUNGER_TO_STARVING` | `600000000000` | `300000000000` à `1200000000000` | Délai entre faim et famine, de 5 à 20 min (10 min par défaut). |
| `SERVER_GS_TOMBSTONE_MODE` | `AddBackpackMaterials` | `AddBackpackMaterials`, `Everything`, `NoTombstone` | À la mort, déposer les matériaux du sac, déposer tout le contenu concerné, ou garder les objets sans tombe, respectivement. |

#### Monde, Brume et exploration

| Variable dans `server.env` | Défaut | Valeurs possibles | Effet en jeu |
|---|---|---|---|
| `SERVER_GS_SHROUD_TIME_FACTOR` | `1` | `0.5` à `2` | Durée de survie dans la Brume. |
| `SERVER_GS_FLAME_LEVEL_FOG_REMOVAL` | `11` | Entier de `0` à `20` | Niveau de Flamme requis pour poser des autels dans la Brume. |
| `SERVER_GS_ENABLE_GLIDER_TURBULENCES` | `true` | `true`, `false` | Active les turbulences en planeur. |
| `SERVER_GS_WEATHER_FREQUENCY` | `Normal` | `Disabled`, `Rare`, `Normal`, `Often` | Fréquence des phénomènes météo. |
| `SERVER_GS_DAY_TIME_DURATION` | `1800000000000` | `120000000000` à `3600000000000` | Durée du jour, de 2 à 60 min (30 min par défaut). |
| `SERVER_GS_NIGHT_TIME_DURATION` | `720000000000` | `120000000000` à `3600000000000` | Durée de la nuit, de 2 à 60 min (12 min par défaut). |
| `SERVER_GS_FISHING_DIFFICULTY` | `Normal` | `VeryEasy`, `Easy`, `Normal`, `Hard`, `VeryHard` | Résistance des poissons pendant la pêche. |
| `SERVER_GS_TAMING_STARTLE_REPERCUSSION` | `LoseSomeProgress` | `KeepProgress`, `LoseSomeProgress`, `LoseAllProgress` | Si un animal prend peur pendant l’apprivoisement, conserver la progression, en perdre une partie ou tout perdre, respectivement. |

#### Ressources, artisanat et expérience

| Variable dans `server.env` | Défaut | Valeurs possibles | Effet en jeu |
|---|---|---|---|
| `SERVER_GS_MINING_DAMAGE_FACTOR` | `1` | `0.5` à `2` | Dégâts de minage par coup, qui influencent le terrain creusé et les ressources extraites. |
| `SERVER_GS_PLANT_GROWTH_SPEED_FACTOR` | `1` | `0.25` à `2` | Vitesse de croissance des plantes. |
| `SERVER_GS_RESOURCE_DROP_STACK_AMOUNT_FACTOR` | `1` | `0.25` à `2` | Quantité de matériaux par pile de butin. |
| `SERVER_GS_FACTORY_PRODUCTION_SPEED_FACTOR` | `1` | `0.25` à `2` | Vitesse de production des ateliers. |
| `SERVER_GS_PERK_UPGRADE_RECYCLING_FACTOR` | `0.5` | `0` à `1` | Part des runes récupérée au recyclage d’une arme améliorée. |
| `SERVER_GS_PERK_COST_FACTOR` | `1` | `0.25` à `2` | Coût en runes des améliorations d’armes. |
| `SERVER_GS_EXPERIENCE_COMBAT_FACTOR` | `1` | `0.25` à `2` | Expérience gagnée en combat. |
| `SERVER_GS_EXPERIENCE_MINING_FACTOR` | `1` | `0` à `2` | Expérience gagnée par le minage. La valeur 0 désactive ce gain. |
| `SERVER_GS_EXPERIENCE_EXPLORATION_QUESTS_FACTOR` | `1` | `0.25` à `2` | Expérience gagnée par l’exploration et les quêtes. |

#### Ennemis et boss

| Variable dans `server.env` | Défaut | Valeurs possibles | Effet en jeu |
|---|---|---|---|
| `SERVER_GS_RANDOM_SPAWNER_AMOUNT` | `Normal` | `Few`, `Normal`, `Automatic`, `Many`, `Extreme` | Quantité d’ennemis présents dans le monde. |
| `SERVER_GS_AGGRO_POOL_AMOUNT` | `Normal` | `Few`, `Normal`, `Many`, `Extreme` | Nombre d’ennemis pouvant attaquer simultanément. |
| `SERVER_GS_ENEMY_DAMAGE_FACTOR` | `1` | `0.25` à `5` | Dégâts infligés par les ennemis ordinaires. |
| `SERVER_GS_ENEMY_HEALTH_FACTOR` | `1` | `0.25` à `4` | Santé des ennemis ordinaires. |
| `SERVER_GS_ENEMY_STAMINA_FACTOR` | `1` | `0.5` à `2` | Endurance des ennemis ordinaires. Une valeur élevée les rend plus difficiles à étourdir. |
| `SERVER_GS_ENEMY_PERCEPTION_RANGE_FACTOR` | `1` | `0.5` à `2` | Portée de détection visuelle et auditive des ennemis ordinaires. |
| `SERVER_GS_THREAT_BONUS` | `1` | `0.25` à `4` | Fréquence des attaques des ennemis ordinaires. |
| `SERVER_GS_PACIFY_ALL_ENEMIES` | `false` | `true`, `false` | Les ennemis ordinaires attendent d’être attaqués avant de riposter. Les boss restent agressifs. |
| `SERVER_GS_BOSS_DAMAGE_FACTOR` | `1` | `0.2` à `5` | Dégâts des attaques des boss. |
| `SERVER_GS_BOSS_HEALTH_FACTOR` | `1` | `0.2` à `5` | Santé des boss. |
| `SERVER_GS_CURSE_MODIFIER` | `Normal` | `Easy`, `Normal`, `Hard` | Risque de malédiction. Easy le désactive, Hard double la probabilité par rapport à Normal. |

Références : [variables de gameplay de l’image Docker](https://github.com/mornedhels/enshrouded-server/blob/main/docs/SERVER_DIFFICULTY.md) et [guide des réglages de Keen Games](https://enshrouded.zendesk.com/hc/en-us/articles/20453241249821-Server-Gameplay-Settings).

## 4. Comprendre les tâches quotidiennes

| Heure de Paris | Tâche | Actions et conséquences |
|---|---|---|
| 02 h 05 | `pull` | Interroge le registre, télécharge l’image si elle a changé et journalise son identifiant local. Le conteneur en cours continue de fonctionner. |
| 02 h 34 | `maintenance` | Recrée le service `game` à partir de l’image locale, même si sa version est identique. Docker accorde jusqu’à 120 secondes pour l’arrêt. Les joueurs sont déconnectés. Le script vérifie ensuite la réponse du jeu pendant 30 minutes au maximum. |
| 03 h 15 | `debian` | Vérifie les paquets, applique les mises à jour Debian autorisées et nettoie le cache APT. Peut redémarrer toute la VM, y compris les autres services hébergés. |
| 04 h 15 | Mise à jour du jeu | Le planificateur **interne au conteneur** vérifie les fichiers du serveur via Steam. Avec `UPDATE_CHECK_PLAYERS=true`, il diffère la mise à jour si des joueurs sont connectés ou si leur présence ne peut pas être déterminée sur le serveur en cours d’exécution. |
| 08 h 00 | `health` | Vérifie les unités systemd en échec, l’espace disque, l’état Compose et la réponse UDP du jeu. Une anomalie entraîne un code de sortie non nul. |

Les quatre tâches de l’hôte partagent un verrou avec l’installation et les exécutions manuelles. Une tâche attend le verrou jusqu’à 10 minutes. Seul le minuteur `health` rattrape une exécution manquée après un arrêt de la VM. L’opération de 04 h 15 est gérée par l’image du jeu et se consulte dans les journaux du conteneur.

### Détail de la maintenance Debian

- **Avant la mise à jour**, le script exécute `dpkg --audit` et `apt-get check`. Une anomalie interrompt la tâche.
- **Pendant la mise à jour**, il actualise les index avec `apt-get update`, puis lance `unattended-upgrade --verbose`. Sa configuration ajoute les origines Debian `trixie`, `trixie-updates` et `trixie-security`.
- **Après la mise à jour**, il répète les contrôles des paquets et exécute `apt-get autoclean` pour retirer les archives obsolètes du cache. Si toutes ces étapes réussissent et que `/run/reboot-required` existe, il demande le redémarrage de la VM. La politique Docker `unless-stopped` permet la reprise du conteneur précédemment en fonctionnement.
- **Sur l’ensemble de la VM**, la configuration APT du projet désactive le rafraîchissement et l’installation périodiques standard pour confier ces opérations à la tâche de 03 h 15. Les minuteurs Debian `apt-daily` et `apt-daily-upgrade` restent activés.

## 5. Exploiter et diagnostiquer

```bash
# Prochaines exécutions des quatre tâches de la VM
systemctl list-timers --all 'enshrouded-*'

# Contrôle immédiat de la VM et du jeu
enshrouded-admin health

# Événements du script, toutes tâches confondues
tail -n 50 /var/log/enshrouded-admin.log

# Sortie détaillée de la maintenance Debian et du contrôle quotidien
journalctl -u enshrouded-debian.service -u enshrouded-health.service --since today

# Démarrage, téléchargement Steam et mises à jour internes du jeu
docker logs --tail 100 -f enshrouded
```

Les actions planifiées peuvent aussi être lancées manuellement. `enshrouded-admin pull` télécharge l’image. `enshrouded-admin maintenance` l’applique avec une interruption du jeu. **`enshrouded-admin debian` applique immédiatement les mises à jour et peut redémarrer la VM**, quelle que soit l’heure.

| Symptôme | Vérification |
|---|---|
| Le conteneur tourne mais le jeu reste indisponible | Lire `docker logs --tail 100 enshrouded`. Un conteneur démarré peut encore télécharger les fichiers Steam. Relancer ensuite `enshrouded-admin health`. |
| Le contrôle local réussit mais un joueur distant ne se connecte pas | Tester depuis le LAN, puis vérifier la destination de la redirection UDP/15637 et les règles du pare-feu. La sonde interroge uniquement `127.0.0.1:15637`. |
| Le contrôle de santé signale une anomalie | Examiner `systemctl --failed` et `df -h / /boot /srv/enshrouded /var/lib/docker`. Le seuil est **90 %** sur chacun des systèmes de fichiers concernés. |
| La maintenance Debian échoue | Lire `journalctl -u enshrouded-debian.service`, puis exécuter `dpkg --audit` et `apt-get check` pour isoler un problème de paquets. |
| Une tâche attend ou signale un verrou occupé | Consulter `systemctl list-jobs` et le journal du script pour identifier l’opération en cours. |

La sonde santé utilise le protocole Steam **A2S_INFO** avec prise en charge du challenge. Elle retente la requête pendant environ une minute lors du contrôle quotidien. Un échec est journalisé et signalé à systemd. Le contrôle ne lance aucune réparation automatique.

## 6. Données persistantes et mise à jour du script

| Emplacement sur la VM | Contenu |
|---|---|
| `/srv/enshrouded/game/` | Données persistantes montées dans `/opt/enshrouded` du conteneur, dont les fichiers serveur et le monde |
| `/srv/enshrouded/server.env` | Paramètres locaux et mot de passe joueur |
| `/srv/enshrouded/admin.password` | Mot de passe administrateur persistant, accessible à root (0600). À inclure dans la sauvegarde privée de la VM. |
| `/srv/enshrouded/admin.env` | Configuration du rôle administrateur, reconstruite à partir du mot de passe persistant |
| `/srv/enshrouded/guest.env` | Paramètres du rôle invité, régénérés à chaque installation |
| `/srv/enshrouded/compose.yaml` | Définition du conteneur, port, montage, arrêt et journaux |
| `/usr/local/sbin/enshrouded-admin` | Copie installée du script, appelée par systemd |
| `/etc/systemd/system/enshrouded-*.{service,timer}` | Services et minuteurs des quatre tâches de l’hôte |
| `/etc/apt/apt.conf.d/52enshrouded-periodic` | Planification APT et origines des mises à jour |
| `/var/log/enshrouded-admin.log` | Événements horodatés du script. Rotation hebdomadaire, huit archives compressées via `/etc/logrotate.d/enshrouded-admin` |

Les journaux du conteneur utilisent le pilote Docker `local`, limité à cinq fichiers de 10 Mo. La persistance du monde couvre la recréation du conteneur. **Le script ne planifie aucune sauvegarde du monde.** Pour une sauvegarde hors VM, inclure les données de jeu et le fichier de paramètres contenant le mot de passe.

Pour mettre à jour le script d’administration, récupérer la nouvelle version du dépôt (`git pull --ff-only` sur le poste de clonage), transférer à nouveau le script, puis relancer la commande d’installation. Elle conserve le répertoire de jeu et le fichier `server.env` existant. Elle régénère le fichier Compose, les unités systemd et les configurations APT et logrotate du projet. Reporter dans le script source toute personnalisation de ces fichiers qui doit survivre à une réinstallation.
