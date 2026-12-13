# 🚀 Base Spatiale Tycoon

Un jeu Roblox de type **tycoon** : chaque équipe construit sa base spatiale, en **solo ou en duo**.
**5 bases par serveur**, disposées en étoile autour d'une station centrale, sur un sol lunaire en gravité réduite.

## Le jeu en bref

| | |
|---|---|
| **Boucle** | Les foreuses font tomber des cristaux sur un tapis roulant → les scanners multiplient leur valeur → la raffinerie les transforme en crédits → on achète de nouvelles constructions. |
| **Contenu** | 23 constructions sur 4 paliers (Avant-poste, Colonie, Station, Métropole) : 9 foreuses, 4 scanners, une 2e ligne de production, 6 bâtiments à revenus passifs, 2 bâtiments multiplicateurs, et la fusée. |
| **Fin de partie** | La **Fusée interstellaire** débloque le **saut hyperespace** (renaissance) : on repart de zéro avec **+50 % de revenus permanents** (les prix augmentent de 25 % à chaque saut). |
| **Duo** | Invitation via le menu *Équipe*. Base et **argent partagés**, **+20 % de revenus**. Chaque binôme a sa propre base duo sauvegardée. |
| **Bonus** | Des **météorites** tombent sur la base : on les récolte en maintenant `E` (ou en touchant le bouton sur mobile). À deux, on en ramasse plus. |
| **Durée** | ~70 min pour finir une première base en solo, ~1 h en duo (sans game pass). |

### Comment fonctionne le duo ?

- Un joueur seul **revendique** une base (cercle vert à l'entrée) : sa **base solo** est chargée.
- Il **invite** un ami (menu 👥 *Équipe*). L'ami accepte : la **base duo de ce binôme** est chargée
  (toute neuve la première fois). Les deux joueurs achètent avec le même porte-monnaie.
- Quand l'un des deux part (ou est retiré), la base duo est sauvegardée et celui qui reste
  **retrouve sa base solo** sur le même terrain.
- Les bases solo ne sont jamais touchées par le duo. Si les deux mêmes amis rejouent ensemble,
  ils retrouvent leur base duo, peu importe qui invite.

## Démarrage rapide (sans rien installer)

1. Ouvre **`build/BaseSpatialeTycoon.rbxl`** dans **Roblox Studio** (double-clic, ou *Fichier > Ouvrir*).
2. Clique sur **▶ Jouer** (F5). Le décor est généré au lancement : en mode édition, la scène est presque vide, c'est normal.
3. **Tester le duo** : onglet **Test** → *Clients and Servers* → choisis **2 joueurs** → **Start**.
   Dans une des fenêtres, ouvre *Équipe* et invite l'autre joueur.

> 💡 Dans Studio, la sauvegarde est **factice** (rien n'est conservé entre deux tests) tant que
> l'accès aux API n'est pas activé : *Accueil > Paramètres du jeu > Sécurité > Enable Studio Access to API Services*.
> Le classement du hub affiche « indisponible » dans ce cas.

## Publier le jeu

1. *Fichier > Publier sur Roblox*.
2. **Taille des serveurs** : 5 bases × 2 joueurs → règle le nombre maximum de joueurs à **10**
   (Creator Dashboard > ton expérience > *Places* > *Server Size*).
3. **Sécurité** : active *Enable Studio Access to API Services* pour tester la vraie sauvegarde dans Studio.
4. Ajoute une icône, des miniatures et une description (voir `workflows/publish-checklist.md` à la racine du dépôt).

## Configurer les achats Robux

Les identifiants sont à `0` : la boutique affiche « bientôt » tant qu'ils ne sont pas remplis.

1. Sur le **Creator Dashboard**, crée les articles (prix suggérés) :

   | Type | Nom | Effet | Prix suggéré |
   |---|---|---|---|
   | Game pass | Crédits x2 | Double tous les revenus (toute l'équipe en profite) | 399 R$ |
   | Game pass | Bottes lunaires | Course +50 %, sauts plus hauts | 99 R$ |
   | Game pass | VIP | +10 % de revenus, tag [VIP] dans le chat | 199 R$ |
   | Produit | Caisse de crédits | 10 min de revenus de la base (min. 500) | 49 R$ |
   | Produit | Coffre de crédits | 1 h de revenus de la base (min. 5 000) | 199 R$ |
   | Produit | Surcharge x2 | Revenus x2 pendant 15 min (cumulable) | 79 R$ |

2. Copie chaque identifiant dans **`ReplicatedStorage > Shared > Monetization`** (fichier `src/shared/Monetization.luau`).

Les achats de produits sont protégés contre les doublons (historique des achats dans la sauvegarde)
et ne sont jamais perdus : si le joueur n'a pas de base au moment de l'achat, Roblox le représente plus tard.

## Personnaliser

| Je veux… | Où ? |
|---|---|
| Changer la gravité, la vitesse, le bonus duo, les météorites… | `src/shared/Config.luau` |
| Changer les prix, revenus, noms, ajouter des constructions | `src/shared/Items.luau` (puis lance les tests) |
| Ajouter des sons / une musique | `src/shared/Sounds.luau` (identifiants `rbxassetid://…`) |
| Remplacer un bâtiment par mon propre modèle 3D | Crée un dossier `CustomModels` dans **ServerStorage** et mets-y un Model nommé comme l'objet (ex. `dome`). Son pivot est placé au centre de l'emprise, au niveau du sol. |
| Modifier l'apparence générée | `src/server/Services/ModelLibrary.luau` (bâtiments) et `WorldBuilder.luau` (décor) |

Plan d'une base (entrée en bas, côté hub) — les numéros sont l'ordre de progression :

![Plan d'une base](docs/plan-base.svg)

## Architecture

```
src/
├── shared/                  → ReplicatedStorage.Shared (serveur + client)
│   ├── Config.luau          réglages généraux
│   ├── Items.luau           catalogue des 23 constructions + plan de la base
│   ├── Economy.luau         calculs purs : prix, multiplicateurs, revenus
│   ├── Monetization.luau    game passes et produits
│   ├── Format.luau          affichage des nombres (1.25K, 3.4M…)
│   ├── Net.luau             RemoteEvents
│   └── Sounds.luau
├── server/                  → ServerScriptService.Server
│   ├── Main.server.luau     démarrage
│   ├── Packages/ProfileStore.luau   sauvegarde (MadStudio, licence Apache 2.0)
│   └── Services/
│       ├── WorldBuilder     décor, hub, 5 bases
│       ├── ModelLibrary     modèles 3D générés par code
│       ├── DataService      sauvegardes joueur et duo (verrou de session)
│       ├── PlotService      bases, équipes, invitations
│       ├── BaseService      achats, crédits, saut hyperespace
│       ├── ProductionService  foreuses, tapis, scanners, raffineries, revenus passifs
│       ├── MeteorService    météorites à récolter
│       ├── MonetizationService  passes et produits (ProcessReceipt)
│       ├── LeaderboardService   classement mondial du hub
│       ├── PlayerService    personnage, leaderstats, réglages
│       └── RateLimiter      anti-spam des RemoteEvents
└── client/                  → StarterPlayerScripts.Client
    ├── Main.client.luau
    ├── Controllers/         State, Hud, Panels, Notifications, Pads, Guide, Effects, ChatTags
    └── UI/                  Theme, Widgets
```

**Sécurité** : toute l'économie est calculée par le serveur. Le client ne fait qu'afficher les attributs
répliqués (`Credits`, `IncomePerSec`…). Chaque RemoteEvent est vérifié (type, droits, fréquence),
les cristaux restent sous l'autorité physique du serveur, et les achats se font en marchant sur
les boutons (détection côté serveur, réservée aux membres de l'équipe).

## Développer avec Rojo (optionnel)

Le code source vit dans `src/` ; le fichier `.rbxl` est généré à partir de lui.

```bash
rojo build default.project.json -o build/BaseSpatialeTycoon.rbxl   # régénérer le place
rojo serve                                                          # synchro en direct avec Studio (plugin Rojo)
lune run tests/run.luau                                             # tests de l'économie et du plan
lune run tests/smoke.luau                                           # génère le monde + toute l'interface avec les vraies classes Roblox
lune run tools/plan.luau                                            # régénérer docs/plan-base.svg
```

⚠️ Si tu modifies les scripts directement dans Studio, ces changements ne sont pas reportés dans `src/`.
Choisis l'un ou l'autre (ou utilise `rojo serve` pour travailler dans les fichiers).

## État actuel

- ✅ Code complet, vérifié par l'analyseur de types Luau (définitions Roblox) et compilé avec Rojo.
- ✅ 1 600+ vérifications automatiques : économie, formatage, plan sans chevauchement, progression complète.
- ✅ Test de fumée : le monde (hub, 5 bases, les 23 bâtiments) et toute l'interface sont construits avec
  les vraies classes Roblox (via Lune) — chaque propriété utilisée est validée.
- ⚠️ **Pas encore testé en jeu dans Roblox Studio** (impossible depuis cet environnement) : fais un premier
  test solo puis duo, et signale-moi les erreurs de la fenêtre *Sortie* (Output) pour que je les corrige.
