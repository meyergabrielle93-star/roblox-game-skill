# 🚀 Base Spatiale Tycoon

Un jeu Roblox de type **tycoon + combat** : chaque équipe construit sa base spatiale, en **solo ou en duo**,
et peut **attaquer les autres** pour piller leur coffre.
**5 bases par serveur**, disposées **en arc de cercle** autour d'une grande **Arène** avec un drapeau à capturer,
sur un sol lunaire en gravité réduite.

![Carte](docs/plan-carte.svg)

## Le jeu en bref

| | |
|---|---|
| **Boucle** | Les foreuses font tomber des cristaux sur un tapis roulant → les scanners multiplient leur valeur → la raffinerie les transforme en crédits → les crédits s'accumulent dans le **coffre-fort** → on va le vider (`E`) pour acheter de nouvelles constructions. |
| **Contenu** | 52 constructions sur 4 paliers (Avant-poste, Colonie, Station, Métropole) : 9 foreuses, 4 scanners, une 2e ligne de production, 17 bâtiments à revenus passifs, 4 bâtiments multiplicateurs, **2 barrières laser, 4 tours de contrôle**, les étages de la tour, les postes et machines du labo, et la fusée. |
| **Tour du QG** | Au fond de chaque base, une tour à **5 niveaux** reliés par un **ascenseur** (`E` monter, `F` descendre) : **sous-sol** où travaillent les scientifiques, **rez-de-chaussée**, **1er et 2e étages** à acheter (4 salles chacun : bureaux, dortoirs, banque spatiale…), et un **toit terrasse** où se construisent la **fusée de la renaissance** et un radar. La flèche guide passe par l'ascenseur quand le prochain achat est à un autre niveau. |
| **Décorations** | **31 décorations** pas chères (environ 11 % du prix total des bâtiments), réparties en **8 chantiers** qui se construisent étape par étape sur un seul bouton : poste de garde (dalle → murs → fenêtres → toit → enseigne), navette, **remparts avec baies vitrées** tout autour de la base, jardin avec fontaine, statue, observatoire, hangar à drones, phare et hologramme. Elles ne rapportent rien et ne changent pas le combat (les tirs les traversent) : elles donnent quelque chose à acheter entre deux gros bâtiments. |
| **Combat** | Les équipes peuvent se battre. **5 armes** se débloquent en améliorant la base (voir plus bas). Les joueurs sans base ne peuvent ni attaquer ni être attaqués ; la **station d'apparition** et la **boutique de scientifiques** sont des **zones sûres**. |
| **Pillage** | Un ennemi peut **piller** le coffre (`F`, maintenir 3 s) : il emporte **35 %** du coffre et doit le **ramener dans sa base**, ralenti. S'il est éliminé avant, le butin **retourne au coffre**. Le coffre est ensuite verrouillé 2 min ; les bases de moins de 5 constructions sont protégées. |
| **Recherche** | À la **Boutique de scientifiques** (entre la station et l'Arène), on ouvre **5 paquets** de plus en plus chers pour recruter **25 scientifiques** à collectionner. Plus le paquet est cher et le scientifique rare, plus il produit de points de recherche dans le **labo du sous-sol** de la tour (touche `R` près du terminal, ou menu 🔬 *Recherche*). L'ouverture d'un paquet est **animée** : le paquet tremble, sa lueur monte de rareté en rareté, se déchire, puis la carte se retourne, avec une mise en scène différente par rareté. Les **avancées scientifiques** débloquent les armes, les armures, le jet pack, les défenses et des bonus de revenus. Piller une base vole aussi une partie de **sa recherche en cours**. |
| **Arène** | Au centre de la carte, un **drapeau** : une équipe qui reste seule 12 s dans le cercle (8 s à deux) le capture et gagne **+15 % de revenus** tant qu'elle le garde. Si plusieurs équipes sont dans le cercle, il est contesté. Pendant la saison de Noël, le drapeau devient un **sapin** (même capture, même bonus) dont la guirlande et l'étoile prennent la couleur de l'équipe qui le tient. |
| **Événements** | **Toutes les 30 minutes** (à xx:00 et xx:30), toutes les équipes sont téléportées dans l'Arène, fermée par un dôme, pour 3 minutes : **Drapeau d'or**, **Mêlée**, **Pluie de cristaux**, **Zone mouvante**, **Pluie de météores** ou **Course au jet pack** (plus **Livraison du Père Noël** pendant la saison), avec le **même équipement pour tous**. Seule sur le serveur, une équipe joue un **défi solo**. L'équipe gagnante est **championne jusqu'au prochain événement** : **+25 % de revenus** et un **titre au-dessus de la tête** (voir plus bas). |
| **Récompenses** | Menu 🎁 *Récompenses* : **calendrier de connexion sur 7 jours**, **cadeaux de temps de jeu** dans la journée, **parrainage** (inviter des amis), et **+10 % de revenus par ami** présent sur le serveur. |
| **Premiers pas** | À chaque connexion, une **cinématique de 10 s** présente le jeu (construction, combat, braquage), puis une de 13 s annonce la saison. « Passer » saute les deux. Un **nouveau joueur** enchaîne avec le **tutoriel** sur sa propre **station d'entraînement**, loin de la carte des autres (voir plus bas). |
| **Passe de saison** | Menu 🎄 *Saison* : saison 1 **« Noël Galactique »** (1er déc. 2026 → 15 janv. 2027), 30 paliers, défis du jour et de la semaine, piste gratuite qui se termine par le **skin de base « Atelier du Père Noël »**, piste premium à 249 R$ (skins, scientifiques exclusifs), calendrier des 12 jours de Noël. |
| **Fin de partie** | La **Fusée interstellaire** débloque le **saut hyperespace** (renaissance) : on repart de zéro avec **+50 % de revenus permanents** (les prix augmentent de 25 % à chaque saut). |
| **Duo** | Invitation via le menu *Équipe*. Base et **argent partagés**, **+20 % de revenus**. Chaque binôme a sa propre base duo sauvegardée. |
| **Téléportation** | Deux boutons en haut au milieu de l'écran : **Ma base** et **Boutique**. Recharge de 15 s ; impossible avec un butin sur soi (il faut le ramener à pied) ou dans les 5 s qui suivent un coup reçu. |
| **Bonus** | Des **météorites** tombent sur la base : on les récolte en maintenant `E` (ou en touchant le bouton sur mobile). À deux, on en ramasse plus. |
| **Durée** | ~1 h 40 pour finir une première base en solo (tour et décorations comprises), sans game pass ni drapeau ; plus rapide en duo. Toutes les avancées : ~4 h 30 (elles sont **conservées** après un saut hyperespace). |

### Scientifiques et avancées

La **Boutique de scientifiques** est au milieu du cercle des bases, sur l'allée entre la station et l'Arène
(zone sûre, à égale distance des bases symétriques). On y ouvre des **paquets de cartes** :
chaque paquet contient **5 scientifiques**, on en reçoit **un au hasard**. Soit **25 scientifiques** à collectionner.

| Rareté | Commun | Rare | Épique | Légendaire | Mythique |
|---|---|---|---|---|---|
| Chance dans chaque paquet | 40 % | 30 % | 20 % | 9 % | 1 % |

| Paquet (prix) | Commun | Rare | Épique | Légendaire | Mythique |
|---|---|---|---|---|---|
| **Stagiaire** (250) | Léo Tournevis · 1 | Zoé Pipette · 1,5 | Max Boulon · 2,5 | Nina Calcul · 4 | Professeur Gribouille · 8 |
| **Laboratoire** (5 000) | Hugo Éprouvette · 2 | Clara Circuit · 3 | Sam Orbite · 5 | Iris Quasar · 8 | Docteure Nébula · 16 |
| **Ingénieur** (60 000) | Tom Propulseur · 4 | Lina Robotix · 6 | Axel Plasma · 10 | Ada Cosmos · 16 | Commandante Vega · 32 |
| **Prix Nobel** (600 000) | Victor Ionique · 8 | Maya Fusion · 12 | Oscar Gravité · 20 | Elsa Antimatière · 32 | Professeur Quantik · 64 |
| **Galactique** (3 M) | Unité R-12 · 15 | Xéna Hyperdrive · 24 | Le Clone du Professeur · 40 | Oracle Stellaire · 64 | Cerveau Cosmique Ω · 128 |

Les nombres sont des **points de recherche par seconde** (PR/s).

- Les prix augmentent de 25 % à chaque saut hyperespace, comme les bâtiments. Les chances sont affichées dans le jeu.
- On peut consulter les paquets partout (bouton *Voir les paquets* du menu 🔬 *Recherche*), mais on n'achète **qu'à la boutique**.
  Les scientifiques pas encore obtenus apparaissent en « ??? ».
- Rythme d'une première partie : Stagiaire dès le début, Laboratoire vers 6 min, Ingénieur vers 30 min,
  Prix Nobel vers 1 h, Galactique vers 1 h 20.
- Le labo garde **8 scientifiques** : un nouveau prend la place du plus lent. S'il est plus lent que tous les autres,
  il repart et 25 % du paquet sont remboursés. La collection, elle, garde tous ceux qu'on a obtenus.
- **Seuls ceux qui ont un poste travaillent** : 3 postes au départ, 5 autres à acheter au sous-sol (« Poste de recherche n°4 » à n°8).
  Les autres attendent près du terminal. Le **Supercalculateur** (×1,25) et l'**Ordinateur quantique** (×1,5) accélèrent toute la recherche.
- Animation d'ouverture, par rareté : **Commun** court et sobre ; **Rare** onde bleue et étincelles ; **Épique** rayons violets
  tournants et bannière ; **Légendaire** flash doré, confettis et reflet sur la carte ; **Mythique** long suspense, écran qui tremble,
  rayons et ondes arc-en-ciel, pluie d'étoiles. Un toucher passe l'animation. Les coéquipiers voient une petite carte.
- La recherche en cours se choisit dans le menu. Si aucune n'est choisie, le labo lance la moins chère disponible.
- **Saut hyperespace** : les avancées, la recherche en cours, les scientifiques et la collection sont **conservés**.
- **Vol de science** : un pillage emporte aussi 25 % de la recherche en cours de la base pillée.
  Une fois le butin ramené, ces points s'ajoutent à l'avancée que l'équipe du pilleur recherchait **au moment du braquage**.
  Si le pilleur est éliminé en route, la science retourne à la base pillée.

| Avancée | Coût (PR) | Débloque |
|---|---|---|
| Automatisation | 1 800 | +10 % de revenus |
| Optique laser | 3 600 | Pistolet laser |
| Champs de force | 7 200 | Barrière laser (entrée) |
| Alliages légers | 14 400 | 🦺 Combinaison renforcée |
| Robotique de combat | 30 000 | Tours de contrôle Alpha et Bêta |
| Plasma contrôlé | 72 000 | Fusil à plasma |
| Métallurgie du titane | 108 000 | 🦺 Armure en titane |
| Propulsion ionique | 120 000 | 🚀 Jet pack |
| Fusion froide | 144 000 | +15 % de revenus |
| Bouclier de coffre | 240 000 | Barrière laser du coffre |
| Exosquelettes | 360 000 | 🦺 Exo-armure |
| Physique des ions | 480 000 | Canon à ions |
| IA de visée | 840 000 | Tours de contrôle Gamma et Delta |
| Blindage quantique | 1 080 000 | 🦺 Armure quantique |
| Électromagnétisme | 1 440 000 | Fusil à rail |

### Armes et défenses

| Arme | Débloquée par | Particularité |
|---|---|---|
| Matraque électrique | Foreuse lunaire (1er achat) | Corps à corps |
| Pistolet laser | Avancée *Optique laser* | Précis, rapide |
| Fusil à plasma | Avancée *Plasma contrôlé* | Tir automatique (maintenir le clic) |
| Canon à ions | Avancée *Physique des ions* | Dégâts de zone, détruit vite les tours |
| Fusil à rail | Avancée *Électromagnétisme* | Très longue portée |

**Armures** : chaque membre de l'équipe porte automatiquement la meilleure armure débloquée par la
recherche de sa base (plastron et épaulières visibles sur le personnage).

| Armure | Avancée | Dégâts reçus | Points de vie |
|---|---|---|---|
| Combinaison renforcée | *Alliages légers* | -10 % | 100 |
| Armure en titane | *Métallurgie du titane* | -15 % | 115 |
| Exo-armure | *Exosquelettes* | -20 % | 130 |
| Armure quantique | *Blindage quantique* | -25 % | 150 |

**Jet pack 🚀** (avancée *Propulsion ionique*) : en l'air, **maintiens Saut** (Espace, bouton de saut sur
mobile, A à la manette) pour voler. 3 s de carburant, recharge en 2,5 s au sol ; une jauge s'affiche en bas
de l'écran. On vole jusqu'à 17 studs de haut, **sous le haut des murs** des bases : on entre toujours par le
portail, et les barrières laser couvrent toute la hauteur des murs. **Pas de vol avec un butin** sur soi
(argent ou science volée) : il faut le ramener à pied. Réglages : `src/shared/Gear.luau`.

Les défenses ci-dessous apparaissent comme boutons d'achat une fois l'avancée correspondante terminée.

| Défense | Effet |
|---|---|
| Barrière laser (entrée) | Blesse les ennemis qui franchissent le portail |
| Tours de contrôle Alpha, Bêta, Gamma, Delta | Un tireur vise l'ennemi le plus proche. Une tour a des points de vie : détruite, elle se répare en 45 s |
| Barrière laser du coffre | Blesse les pilleurs autour du coffre |

Les bases sont entourées de **murs d'énergie** : on n'y entre que par le portail (les tirs, eux, traversent les murs).

**Vengeance ⚡ (25 R$)** : quand un joueur t'élimine, un bouton « Vengeance : … » apparaît en haut de l'écran
pendant 2 minutes. Payé, un éclair foudroie ce joueur (même dans une zone sûre) ; son butin est rendu comme
pour toute mort. Une seule vengeance par mort, elle ne compte pas comme une élimination et ne permet pas de
contre-vengeance. Si la cible est morte ou sous son bouclier, la foudre l'attend 90 s ; si elle part ou ne
revient pas à temps, l'acheteur reçoit 5 min de revenus à la place. Réglages : `Config.Revenge`.

### Événements de l'Arène (toutes les 30 minutes)

1. **1 minute avant**, une annonce s'affiche et le bandeau en haut de l'écran lance le compte à rebours.
2. Tous les joueurs **actifs** qui ont une base sont **téléportés dans l'Arène**, fermée par un **dôme d'énergie**.
   Pendant l'événement : **pas de pillage**, pas de téléportation, le drapeau (ou le sapin) de l'Arène
   **disparaît** pour laisser la place au mini-jeu, la **flèche guide est masquée**,
   et un joueur éliminé **réapparaît dans l'Arène**. Les joueurs sans base restent dehors.
3. Après **3 minutes**, l'équipe au meilleur score gagne (égalité : plusieurs gagnants). Les **30 dernières
   secondes**, les points comptent **double** (« Points ×2 »).
4. Le bandeau affiche le **podium** (🥇🥈🥉) et le **meilleur joueur**, puis chacun est renvoyé dans sa base.

**Équité** (pour que les nouveaux joueurs aient leur chance) :
- **Même équipement pour tous** : matraque et pistolet laser, **sans armure**. Les armes, l'armure et le jet
  pack débloqués par la recherche, et les **bottes lunaires** (game pass), ne servent pas dans l'Arène.
  Tout revient à la fin du mini-jeu.
- **Pas de Vengeance** pendant un mini-jeu : le bouton disparaît et son délai est **mis en pause** ; une
  élimination de mini-jeu n'ouvre pas de Vengeance.
- **Seul face à un duo** : les points d'un joueur seul comptent **×1,5** (une **vie en plus** à la Pluie de météores).
- **Absents** : un joueur qui n'a rien fait depuis **2 minutes** n'est pas emmené et ne gagne rien. S'il
  revient pendant le mini-jeu (et qu'il reste au moins 20 s), il **rejoint l'Arène** avec son équipe.

| Événement | But |
|---|---|
| 🏴 Drapeau d'or | Attraper le drapeau d'or et le garder : 1 point par seconde. Le porteur éliminé le lâche. |
| ⚔️ Mêlée de l'Arène | 1 point par élimination d'un adversaire. |
| 💎 Pluie de cristaux | Ramasser les cristaux qui tombent du ciel (les dorés valent 3 points). |
| 🎯 Zone mouvante | 1 point par seconde passée **seul** dans la zone, qui se déplace toutes les 25 s. |
| ☄️ Pluie de météores | Des **zones rouges** préviennent 1,6 s avant chaque impact, de plus en plus souvent. Touché = éliminé (retour à la base). La **dernière équipe debout** gagne ; 1 point par seconde en jeu. Pas d'arme. |
| 🚀 Course au jet pack | Tout le monde reçoit un **jet pack** (plafond relevé sous le dôme) : traverser un **anneau** rapporte 1 point (3 pour un doré). Pas d'arme. |
| 🎁 Livraison du Père Noël *(saison de Noël uniquement)* | Le traîneau lâche des cadeaux dans l'Arène : on les ramasse et on les porte à la cheminée de son équipe (1 point, 3 pour un cadeau doré). Le porteur éliminé lâche son cadeau, que les autres peuvent voler. |

**Récompenses** : l'équipe gagnante reçoit **10 min de revenus**, **+25 % de revenus** et le **titre** de
l'événement (ex. « ⚔️ Gladiateurs de l'Arène ») au-dessus de la tête et dans le chat, **jusqu'au prochain
événement**. Le titre suit les joueurs, même s'ils changent de base. Chaque participant reçoit 3 min de revenus.
Il faut au moins **2 équipes** actives. **Défi solo** : si une seule équipe est là, un mini-jeu jouable seul
(cristaux, météores, jet pack, ou livraison à Noël) est lancé avec un **score à atteindre** (ex. 40 cristaux,
120 s de survie, 25 anneaux) : réussi, il rapporte **5 min de revenus** (sans titre ni bonus de champion),
raté, la récompense de participation. Dans Studio, un mini-jeu de duel lancé à la main se joue aussi seul,
pour tester. Pour tester sans attendre :
connecté avec ton compte créateur, menu ⚔️ *Combat* → **Lancer un événement (créateur)**.
Réglages : `src/shared/Events.luau`.

### Passe de saison — Saison 1 « Noël Galactique »

Active du **1er décembre 2026 au 15 janvier 2027** (les récompenses restent récupérables 7 jours de plus).
Menu **🎄 Saison** (en haut du menu de gauche, avec une pastille quand une récompense attend).
Pendant la saison, la carte se décore toute seule : sapin à la place du drapeau de l'Arène, sapin hologramme
dans la station, bonshommes de neige, sapins et cadeaux autour de la boutique, guirlandes lumineuses sur les
clôtures des bases, couronnes sur les portails, lampadaires en sucre d'orge, neige au sol et sur les rochers.
Tout ce décor est sans collision et laisse passer les tirs ; il disparaît à la fin de la saison.

- **30 paliers** gagnés avec des **⭐ étoiles de Noël** : 2 étoiles par minute de jeu, **3 défis du jour**
  et **3 défis de la semaine** (construire, piller, éliminer, gagner un événement, ouvrir des paquets…).
  Un joueur qui joue 30 min par jour finit le passe en ~25 jours.
- **Piste gratuite** : de toutes petites surprises à chaque palier (quelques minutes de revenus, Surcharge
  de 5 à 10 min, Paquets Laboratoire, titre « ❄️ Explorateur d'hiver »), puis au **dernier palier** le
  **skin de base « Atelier du Père Noël » 🎁** : parquet de l'atelier, néons verts, guirlandes lumineuses
  sur la clôture, sucres d'orge, couronnes sur le portail et piles de cadeaux.
- **Piste premium** (passe à 249 R$) : traînée de flocons, thème « Noël Galactique » (sol enneigé),
  titre « 🎅 Lutin de l'espace », jet pack traîneau, armure du Père Noël spatial, le scientifique exclusif
  **Lutin Ingénieur** (palier 20) et, au palier 30, le **Père Noël Quantique**, plus des crédits, Surcharges
  et paquets. Le passe est rétroactif : on récupère tous les paliers premium déjà atteints.
- **Rien de payant ne fait gagner les combats** : les skins d'armure et de jet pack sont purement visuels
  (ils s'affichent une fois l'armure ou le jet pack débloqués par la recherche), et les scientifiques
  exclusifs ne sont pas plus rapides qu'un Légendaire du Paquet Prix Nobel.
- **Offrir le passe** à un joueur du serveur (même prix) ; **+5 paliers** (49 R$).
- **Calendrier des 12 jours de Noël** (24 décembre → 4 janvier) : un cadeau par jour, en plus de la
  connexion quotidienne.
- **Ambiance** pendant la saison : neige, sapin hologramme dans la station, rochers enneigés, traîneau du
  Père Noël dans le ciel, astuces de Noël à l'écran de chargement, et le mini-jeu **Livraison du Père Noël**.
- Les objets gagnés restent pour toujours (menu Saison → *Mes objets de saison*) mais ne seront plus
  jamais disponibles ensuite.

Pour la saison suivante, il suffit de changer `Season.Current` (identifiant, dates, histoire) et les listes
de récompenses dans `src/shared/Season.luau` : la progression repart de zéro, les objets gagnés restent.

### Cinématiques et tutoriel

**Cinématique de lancement** (permanente, 10 s, à chaque connexion) : trois plans séparés par un court fondu.
1. Un joueur construit sa base : il marche sur les boutons et les bâtiments sortent du sol.
2. Combat dans l'Arène, de part et d'autre du drapeau : un joueur rouge est touché et tombe.
3. Braquage : l'alarme sonne, le pilleur part avec le butin et s'enfuit par le portail sous les tirs des tours.

Le titre du jeu apparaît à la fin. La base filmée est une vraie base construite par le serveur au démarrage
(`ReplicatedStorage.IntroStage`) ; chaque joueur la copie chez lui le temps de la cinématique, derrière les
montagnes, donc personne d'autre ne la voit. Les personnages sont des astronautes en blocs animés par le code.
Le bouton « Passer » (après 0,8 s) saute aussi la cinématique de la saison.
Minutage, légendes et bâtiments : `src/shared/Intro.luau` ; mise en scène : `src/client/Controllers/LaunchIntro.luau`.

**Effets de cinéma** (les deux cinématiques, `src/client/UI/CinemaFx.luau`) : étalonnage des couleurs par plan
(chaud pour la construction, froid et contrasté pour le combat, rouge qui pulse avec l'alarme, bleuté pour Noël),
flou d'arrière-plan sur le sujet filmé, halo lumineux renforcé, vignette, caméra « à l'épaule » avec des chocs
(atterrissage des bâtiments, joueur touché, explosion du coffre), particules (poussière de construction,
étincelles d'impact, feu, fumée et pièces d'or à l'explosion, traînée dorée du butin, poussière d'étoiles
derrière le traîneau), tirs qui éclairent ce qu'ils frôlent, titres qui arrivent avec un rebond et un reflet.
Tout est local au joueur et retiré à la fin ; l'image du jeu revient comme avant. Les réglages de chaque plan
sont dans `LaunchIntro.Looks` et `SeasonIntro.Looks`.

**Cinématique de saison** (pendant la saison, à chaque connexion, juste après la précédente) : vol de caméra
au-dessus de la carte, le traîneau du Père Noël suivi de près, puis les deux grands prix de la saison
**en silhouette** (environ 13 s, bouton « Passer » après 1,5 s).

**Tutoriel** (nouveaux joueurs uniquement, c'est-à-dire ceux qui n'ont encore rien construit) :
- Le joueur arrive sur **sa propre station d'entraînement**, en orbite loin de la carte : personne ne peut
  l'y déranger. **NOVA**, l'IA de la station, le guide en bas de l'écran ; l'objectif en cours, des
  pastilles de progression et les crédits d'entraînement s'affichent en haut, et une **flèche** rebondit
  au-dessus de ce qu'il faut faire.
- Il fait les **5 premières constructions du vrai jeu** (mêmes machines, mêmes prix), avec des crédits
  d'entraînement qui tombent **5 fois plus vite**. Entre deux constructions : **vider son coffre**,
  **repousser un drone pillard** qui vide le coffre, et ouvrir un **paquet de bienvenue** (scientifique
  Rare ou mieux, avec l'animation d'ouverture).
- À la 5e construction : **diplôme**. La station est démontée et le joueur atterrit à la station
  d'apparition. Sa **prime de diplôme** (de quoi reconstruire ses 5 constructions + le scientifique du paquet)
  l'attend dans la première base qu'il revendique.
- **Passer** le tutoriel est possible à tout moment (bouton en haut à gauche, à confirmer), sans prime.
  Les menus, la téléportation et les événements de l'Arène sont désactivés pendant le tutoriel.
- **Refaire le tutoriel** : menu ⚙️ *Réglages* (sans nouvelle prime).

Réglages : `src/shared/Tutorial.luau` (étapes, textes de NOVA, vitesse des crédits, drone).

### Style des menus

Style doux validé ensemble : panneaux **crème** aux contours **lilas**, neige sur le haut des fenêtres,
boutons pastel avec un petit rebord, titres en police épaisse. Les récompenses du passe sont montrées avec
un **aperçu 3D** de l'objet, et celles qui ne sont pas encore atteintes en **silhouette** à deviner.
Couleurs et polices : `src/client/UI/Theme.luau`.

**Textes** : courts et simples, au tutoiement, sans majuscules d'insistance ni avalanche de « ! ».
Les noms de lieux sur la carte (station, boutique, drapeau, bases libres) sont petits et
disparaissent pendant les cinématiques.

### Récompenses de fidélité

| Récompense | Fonctionnement |
|---|---|
| 📅 Connexion quotidienne | Un cadeau par jour, sur un calendrier de **7 jours** (crédits, paquets de scientifiques, Surcharge x2 ; le jour 7 donne 45 min de revenus + un Paquet Prix Nobel). Rater un jour remet la série au jour 1. |
| ⏱️ Temps de jeu | Cadeaux à **5, 15, 30, 45, 60 et 90 minutes** de jeu dans la journée (remis à zéro à minuit UTC). |
| 👥 Parrainage | Bouton **Inviter un ami** : pour chaque ami qui rejoint grâce à l'invitation, **10 min de revenus + un Paquet Ingénieur** (une seule fois par ami). Paliers : 3 amis (Paquet Prix Nobel), 5 amis (Paquet Galactique + titre « 🤝 Ambassadeur »), 10 amis (Paquet Galactique + titre « 🌟 Légende du recrutement »). L'ami invité reçoit un cadeau de bienvenue. Si le parrain n'est pas sur le même serveur, sa récompense l'attend à sa prochaine connexion. |
| 🤝 Jouer entre amis | **+10 % de revenus par ami** Roblox présent sur le serveur (hors coéquipier), jusqu'à +30 %. |

Les récompenses vont dans la base : il faut en avoir une pour les récupérer (celles du parrainage attendent).
Une pastille rouge sur le bouton 🎁 signale un cadeau à récupérer, et la fenêtre s'ouvre seule quand
celui du jour est disponible. Réglages : `src/shared/Rewards.luau`.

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
4. **Tester le combat** : lance **3 joueurs** ; deux revendiquent chacun une base. Le menu ⚔️ *Combat*
   rappelle les règles, les armes débloquées et l'état des défenses.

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
   | Game pass | Thème Or | Néons dorés et sol en feuille d'or pour la base (décoratif) | 79 R$ |
   | Game pass | Thème Glace | Néons bleu glacier et sol gelé (décoratif) | 79 R$ |
   | Game pass | Thème Lave | Néons orange et sol de lave (décoratif) | 79 R$ |
   | Produit | Pack de départ | Une fois par joueur : scientifique Rare ou mieux du Paquet Laboratoire, 15 min de Surcharge x2, Traînée cosmique permanente | 49 R$ |
   | Produit | Largage pour le serveur | Toutes les bases du serveur reçoivent 5 min de revenus (min. 1 000), celle de l'acheteur 10 min ; annonce à tout le serveur | 99 R$ |
   | Produit | Vengeance | Foudroie le joueur qui vient d'éliminer l'acheteur (bouton visible 2 min après la mort) ; sinon 5 min de revenus (min. 500) | 25 R$ |
   | Produit | Caisse de crédits | 10 min de revenus de la base (min. 500) | 49 R$ |
   | Produit | Coffre de crédits | 1 h de revenus de la base (min. 5 000) | 199 R$ |
   | Produit | Surcharge x2 | Revenus x2 pendant 15 min (cumulable) | 79 R$ |
   | Produit | Passe de saison | Débloque la piste premium du passe de saison (rétroactif). Déjà premium : +5 paliers | 249 R$ |
   | Produit | Offrir le passe de saison | Offre la piste premium à un joueur choisi sur le serveur (s'il est parti entre-temps, le cadeau l'attend) | 249 R$ |
   | Produit | +5 paliers de saison | Avance de 5 paliers ; passe terminé : 20 min de revenus (min. 5 000) | 49 R$ |

2. Copie chaque identifiant dans **`ReplicatedStorage > Shared > Monetization`** (fichier `src/shared/Monetization.luau`).

Les achats de produits sont protégés contre les doublons (historique des achats dans la sauvegarde)
et ne sont jamais perdus : si le joueur n'a pas de base au moment de l'achat, Roblox le représente plus tard.

- **Pack de départ** : le bouton disparaît de la boutique une fois acheté. Chances du scientifique, affichées dans
  la boutique : Rare 50 %, Épique 33,3 %, Légendaire 15 %, Mythique 1,7 %. Si le labo est déjà plein de
  scientifiques plus rapides, le prix du Paquet Laboratoire est rendu en crédits. La traînée se désactive dans les Réglages.
- **Thèmes** : ils changent les néons, les murs, l'allée, les bâtiments et le sol de la base, mais pas la couleur
  d'équipe (cercle, nom sur le portail, drapeau de l'Arène). Le thème est sauvegardé avec la base ; n'importe quel
  membre qui possède le pass peut l'appliquer depuis la boutique 🛒. Couleurs et sols : `src/shared/Themes.luau`.
- **Largage** : une caisse tombe en parachute sur le coffre de chaque base, avec une bannière « offert par … ».
- **Vengeance** : pas listée dans la boutique ; elle s'achète avec le bouton qui apparaît après une élimination.

## Lire les rapports de bugs et suggestions

Les joueurs écrivent depuis le menu **📝 Signaler** (bug ou suggestion, 10 à 500 caractères).
Sont joints automatiquement : pseudo, numéro de base, appareil (ordinateur, mobile…), version du jeu et date.
Limites anti-spam : un message par minute et 5 par partie et par joueur. Les 300 derniers sont gardés.

**Dans le jeu** : connecte-toi avec le compte qui a créé le jeu (ou le propriétaire du groupe), ouvre
**📝 Signaler** : la section **Rapports reçus** liste les 40 derniers messages. Le bouton
**Traité** supprime un message. Les textes affichés en jeu sont filtrés par Roblox (certains mots
peuvent apparaître en ###). Pour donner l'accès à d'autres comptes : `Config.AdminUserIds`
dans `src/shared/Config.luau` (identifiants numériques). Dans Studio, tout le monde voit la section,
et chaque rapport envoyé s'affiche aussi dans la fenêtre *Sortie*.

**Dans Studio, texte complet** (jeu publié, *Enable Studio Access to API Services* activé) :
ouvre *Affichage > Barre de commande* et colle :

```lua
require(game.ServerScriptService.Server.Services.ReportStore).print()
```

Les rapports s'affichent dans la fenêtre *Sortie*, du plus récent au plus ancien
(`.print(10)` pour les 10 derniers).

## Personnaliser

| Je veux… | Où ? |
|---|---|
| Changer la gravité, la vitesse, le bonus duo, les météorites… | `src/shared/Config.luau` |
| Régler le coffre, le pillage, le drapeau, la carte | `src/shared/Config.luau` (sections *Coffre*, *Combat*, *Arène*, *Monde*) |
| Changer les dégâts, cadences, portées des armes ou ce qui les débloque | `src/shared/Weapons.luau` |
| Changer les événements de l'Arène (fréquence, durée, bonus et récompenses des champions, réglages de chaque mode) | `src/shared/Events.luau` |
| Changer les récompenses quotidiennes, de temps de jeu, de parrainage ou le bonus entre amis | `src/shared/Rewards.luau` |
| Changer le passe de saison (dates, paliers, récompenses, défis, calendrier, objets) ou préparer la saison suivante | `src/shared/Season.luau` ; scientifiques exclusifs : `Research.SeasonScientists` ; thèmes de saison : `src/shared/Themes.luau` |
| Changer le décor d'un thème (guirlandes, sucres d'orge, cadeaux de l'Atelier du Père Noël) | `src/server/Services/ThemeDecor.luau` |
| Changer les armures (réduction, points de vie, couleurs) ou le jet pack (carburant, vitesse, altitude) | `src/shared/Gear.luau` ; leurs modèles 3D : `src/server/Services/GearModels.luau` |
| Changer les paquets, leurs prix, les 25 scientifiques, les chances, les avancées | `src/shared/Research.luau` |
| Déplacer ou agrandir la boutique de scientifiques | `src/shared/Config.luau` (`Config.Shop`) |
| Changer la recharge ou les règles de la téléportation | `src/shared/Config.luau` (`Config.Travel`) |
| Changer la durée du bouton de Vengeance ou l'attente de la foudre | `src/shared/Config.luau` (`Config.Revenge`) |
| Changer les prix, revenus, noms, défenses, ajouter des constructions | `src/shared/Items.luau` (puis lance les tests) |
| Changer les décorations (prix, étapes, emplacement des chantiers) | `src/shared/Items.luau` (section *Décorations* et `Layout.Decor`) ; leurs modèles 3D : `src/server/Services/DecorModels.luau` |
| Ajouter des sons, des musiques ou des textures | `src/shared/Sounds.luau` et `src/shared/Textures.luau` (voir [Sons, musiques et textures](#sons-musiques-et-textures)) |
| Remplacer un bâtiment par mon propre modèle 3D | Crée un dossier `CustomModels` dans **ServerStorage** et mets-y un Model nommé comme l'objet (ex. `dome`). Son pivot est placé au centre de l'emprise, au niveau du sol. |
| Modifier l'apparence générée | `src/server/Services/ModelLibrary.luau` (bâtiments) et `WorldBuilder.luau` (décor) |
| Changer les couleurs du sol de la planète, la lumière, l'horizon | `WorldBuilder.luau` (tableau `Planet` et `setupLighting`) |
| Réafficher la liste des joueurs de Roblox (masquée : l'encart des crédits occupe le coin en haut à droite) | `src/shared/Config.luau` (`Config.ShowPlayerList = true`) |
| Changer l'écran de chargement (astuces, durée minimale, bouton Passer) | `src/first/LoadingScreen.luau` (en haut du fichier) |
| Plus ou moins de néon sur les bâtiments | `ModelLibrary.luau` (`NEON_MAX_FACE` : taille maximale d'une pièce néon) et le halo dans `setupLighting` (`BloomEffect`) |
| Régler les vaisseaux du ciel et les étoiles filantes (nombre, vitesse, fréquence) | `src/client/Controllers/SkyController.luau` (en haut du fichier) |
| Changer la forme des vaisseaux | `src/shared/Spaceships.luau` |

Plan d'une base (entrée en bas, côté Arène) — les numéros sont l'ordre de progression :

![Plan d'une base](docs/plan-base.svg)

![Plan de la tour du QG](docs/plan-tour.svg)

### Écran de chargement

Il remplace celui de Roblox dès les premières secondes, dans un style **« Crépuscule »** réaliste : un paysage
de la planète au coucher du soleil (zoom très lent), le titre en lettres fines à gauche, la **liste des vraies
étapes** du chargement (connexion, planète, 5 bases, interface, **textures et sons**, personnage) qui se cochent
« OK » une à une, une fine barre de progression, et une astuce de jeu en bas à droite qui change toutes les 4,5 s.

**Textures et sons** : une fois la carte et l'interface arrivées, l'écran demande à Roblox de télécharger toutes
les images, textures, maillages, bruitages et musiques du jeu (`ContentProvider:PreloadAsync`), et reste affiché
tant qu'il en reste : le joueur arrive sur une carte déjà texturée, sans son manquant. L'étape affiche le vrai
avancement (fichiers reçus / fichiers en attente). Un fichier introuvable ne bloque pas l'écran.

Il reste affiché au moins 8 s (le temps de lire deux astuces), propose « Passer » après 3 s pour entrer sans
attendre, et se ferme de toute façon au bout de 2 min (connexion très lente). Ces durées sont en haut de
`src/first/LoadingScreen.luau` (`MIN_TIME`, `SKIP_AFTER`, `TIMEOUT`).

**Image de fond** : le fichier `assets/loading-background.png` (1024 × 576) est à importer une fois sur Roblox,
puis son identifiant se colle dans `LoadingScreen.BackgroundImage` (en haut de `src/first/LoadingScreen.luau`),
(actuellement `"rbxassetid://105322147957023"`). S'il est vide, un crépuscule dessiné (ciel, dunes, colonie
éclairée) s'affiche à la place ; il sert aussi de fond le temps que l'image se télécharge.

### Style graphique

Style **réaliste « base sur Mars »** : couleurs sobres et usées, ciel martien, sol rouille, roches et
colonnes de basalte, formes **arrondies** et sol en **relief lisse**.

**Palette réaliste** (`src/server/Services/Realism.luau`) :

- Une passe sur toute la carte, les bases, les bâtiments achetés, la station d'entraînement et la scène de la
  cinématique : chaque couleur garde sa teinte mais perd environ 60 % de sa saturation, les blancs purs sont
  ternis, et une pointe de poussière rouille se dépose partout.
- Les grandes bandes en néon deviennent du métal peint ; seules les petites LED restent lumineuses, en couleur
  atténuée. Les lumières perdent aussi de leur saturation.
- Ne changent pas : les couleurs d'équipe et de palier (les thèmes de base les reconnaissent toujours), les
  barrières laser, les champs de force et tout ce qui porte l'attribut `KeepStyle`.
- Couleurs d'équipe adoucies (bleu acier, prune, cuivre, vert olive, violet ardoise), boutons d'achat vert
  sauge et rouge brique, panneaux du décor en police technique (`WorldBuilder.LabelFont`).
- Réglages en haut du fichier : `Saturation`, `MaxValue`, `Dust` et `DustShare`.

**Planète** :

- **Ciel martien** : beige caramel et brumeux le jour, coucher de soleil **bleuté** autour du soleil (comme
  sur Mars), nuit bleu nuit peu éclairée.
- **Sol** rouille, grès ocre, croûte de sel pâle et basalte sombre.
- Plus d'arbres fluorescents ni de cristaux lumineux : des **orgues de basalte** (colonnes hexagonales sombres)
  et davantage de rochers.
- Deux **petites lunes** irrégulières à la place des grosses planètes du ciel.

**Rendu « film »** :

- **Lumière** : la lumière ambiante est basse et le ciel éclaire et se reflète sur les matières
  (`EnvironmentDiffuseScale` et `EnvironmentSpecularScale` à 1). Les ombres du soleil sont nettes et le soleil
  est petit, comme vu à travers une vraie atmosphère.
- **Heure dorée** : à l'aube et au crépuscule, la lumière est rasante et chaude, les ombres sont longues et
  les rayons du soleil sont visibles.
- **Étalonnage** : couleurs un peu désaturées et contrastées, chaudes le jour, bleutées la nuit.
- **Profondeur de champ** (`src/client/Controllers/FilmLook.luau`) : la mise au point suit le joueur, et les
  lointains (montagnes, autres bases) s'adoucissent légèrement. Les cinématiques coupent ce flou le temps de
  leur propre mise au point.
- **Vignette discrète** : bords de l'image légèrement assombris, sous l'interface.
- **Matières par rôle** (`src/server/Services/Detailing.luau`) : coque en peinture grainée (`Plastic`),
  pièces grises en métal brossé, socles en béton, gaines des câbles en caoutchouc. Les couleurs vives restent de
  la peinture lisse.
- **Joints de panneaux** : de fines rainures découpent les grandes faces de coque en panneaux d'environ
  4 studs, pour qu'on lise l'échelle des bâtiments. Ils disparaissent quand la texture de coque est importée,
  car elle dessine déjà les panneaux.
- **Sable accumulé** : congères pâles au pied des grands murs, du côté d'où vient le vent.
- **Tourbillons de poussière** (`src/client/Controllers/DustDevils.luau`) : trois tourbillons errent sur les
  dunes, deux derrière les bases et un entre l'Arène et les bases. Ils naissent, traversent et s'éteignent.

- **Cycle jour/nuit** (`src/shared/DayNight.luau`) : 20 min de jour puis 10 min de nuit, le même pour tous les
  joueurs (horloge du serveur). Le soleil se lève et se couche, le ciel, l'atmosphère, les nuages et
  l'étalonnage passent en douceur par l'aube, le plein jour, le crépuscule et la nuit. Les durées et les
  ambiances se règlent en haut du fichier (`Enabled = false` remet l'heure fixe de `Config.Lighting`).
  Le jour, le ciel est beige caramel et brumeux ; au crépuscule, l'horizon autour du soleil devient bleu.
- **Lumières douces** (`src/shared/SoftLight.luau`) : aucune lumière ne dépasse une intensité de 1,2, le halo
  lumineux est faible et les liserés lumineux sont en néon voilé. Les lampadaires et les lampes
  du décor s'allument à la tombée de la nuit et baissent ou s'éteignent le jour.
- **Sol en relief lisse** (`src/server/Services/PlanetTerrain.luau`), en **Terrain** de Roblox : plat sous les
  bases, l'Arène, les allées, la station et la boutique ; ailleurs, grandes ondulations, **crêtes de dunes**
  allongées par le vent, petites rides, **cratères** d'impact, et un bourrelet de dunes qui monte vers les
  montagnes. Le matériau suit la pente et forme des plaques : sable, grès clair sur les pentes, sol sombre,
  croûte de sel. Le relief est calculé une fois (une colonne tous les 4 studs) puis écrit par tuiles.
  Hors de Roblox (tests), le sol en facettes (`PlanetSurface.luau`) le remplace.
- **Nature** : gros rochers et **aiguilles de roche** en strates en Terrain (formes fondues), galets ronds à
  moitié enterrés, **orgues de basalte** (4 à 7 colonnes hexagonales de hauteurs inégales).
- **Arêtes arrondies** (`src/server/Services/Soften.luau`) : les pavés des clôtures, du portail, de la tour,
  de la station, de la boutique et des bâtiments achetés ont leurs arêtes arrondies (deux pavés et quatre
  cylindres, même encombrement et mêmes collisions). Le néon, le verre, les panneaux et tout ce qui est animé
  restent tels quels. Les socles ont des coins arrondis.
- **Bâtiments** : les gris deviennent coque blanc cassé, acier et gris anthracite (`ModelLibrary.restyle`) ; les
  couleurs d'équipe et de palier restent. Chaque bâtiment est posé sur une **dalle de béton** cerclée de métal
  bordée d'un liseré lumineux discret. Des **câbles** posés au sol le relient au coffre : bleu pâle pour
  l'énergie, ocre pour les multiplicateurs.
- **Ambiance animée** (`src/client/Controllers/Ambience.luau`, calculée sur l'appareil du joueur) : poussière
  portée par le vent et nappes au ras du sol, poussière sous les pas, impulsions lumineuses dans les câbles, vapeur au pied de la fusée. Rien ne s'anime loin de la
  caméra.
- **Labo du sous-sol** : cuves vertes avec un spécimen en silhouette qui flotte et des bulles, hologramme d'ADN
  qui tourne, bandes lumineuses cyan le long des murs.
- Sol des bases en **dallage** avec **bandes de sécurité** (`FloorTiles.luau`, teint par les thèmes).
- Éclairage **Future** et **matériaux 2022** de Roblox (réglés dans `default.project.json`).
- Les montagnes sont en **Terrain** ; une limite invisible ferme la carte.
- **Neige de Noël** : pendant la saison, des plaques de sable et le haut des gros rochers deviennent de la
  neige dans le Terrain, puis reprennent leur matériau à la fin de la saison.
- **Textures** fournies (`assets/textures`) : à importer une fois, voir [Textures](#textures-srcsharedtexturesluau).

## Sons, musiques et textures

Tous les emplacements sont déjà branchés dans le jeu. Il ne reste qu'à coller des identifiants. Un emplacement vide reste silencieux (ou garde le matériau Roblox d'origine), sans erreur.

### Bruitages (`src/shared/Sounds.luau`)

1. Dans Studio : *Affichage > Boîte à outils*, catégorie **Audio**. Tape les mots de la colonne « Chercher ».
2. Écoute et choisis de préférence un son **publié par Roblox** (utilisable dans tous les jeux).
3. Clic droit sur le son > **Copier l'ID de la ressource**, puis colle-le dans `id = "rbxassetid://…"`.

Les tirs, impacts, constructions et météorites sont joués à l'endroit où ils se passent : on les entend moins de loin. « Son de secours » = le petit « ping » fourni avec Roblox, en attendant mieux.

| Emplacement | Quand | Chercher | État |
|---|---|---|---|
| `Click` | clic sur un bouton | ui click soft | vide |
| `MenuOpen` | ouverture d'un menu | ui whoosh open menu | vide |
| `Notify` | notification | notification pop | son de secours |
| `Error` | action refusée | ui error buzz | vide |
| `Teleport` | téléportation | sci-fi teleport | son de secours |
| `Invite` | invitation d'équipe | message notification chime | son de secours |
| `Purchase` | achat d'un bouton de la base | cash register purchase | rempli |
| `Build` | bâtiment qui apparaît | construction build pop | vide |
| `Collect` | météorite récoltée, coffre vidé | coins collect | son de secours |
| `CrystalPick` | cristal ramassé (Pluie de cristaux) | crystal chime pickup | rempli |
| `Meteor` | météorite qui tombe | meteor falling whoosh | vide |
| `MeteorImpact` | météorite qui touche le sol | explosion rumble impact | vide |
| `Rebirth` | saut hyperespace | rocket launch | vide |
| `Airdrop` | largage | parachute drop crate | son de secours |
| `Shoot` | tir | laser gun shot | rempli |
| `ShootHeavy` | tir du fusil à rail ou du canon à ions | railgun heavy laser shot | vide |
| `Melee` | coup de matraque | punch swing whoosh | vide |
| `TowerShot` | tir d'une tour | turret laser shot | vide |
| `Impact` | impact d'un tir | laser impact hit | vide |
| `Hurt` | tu es touché | hurt damage hit | vide |
| `Eliminated` | tu es éliminé | game over knockout | rempli |
| `Zap` | barrière laser | electric zap shock | vide |
| `Jetpack` | jet pack (en boucle) | jetpack thruster loop | vide |
| `Revenge` | foudre de la Vengeance | thunder lightning strike | son de secours |
| `VaultBlast` | explosion du coffre pillé | explosion fire blast | rempli |
| `Alarm` | alarme de la base pillée, en boucle jusqu'à ce que le pilleur rentre ou meure | alarm siren sci-fi | rempli |
| `RaidSuccess` | butin ramené | treasure loot success | vide |
| `PackOpen` | ouverture d'un paquet | paper tear card pack | rempli |
| `RareScientist` | scientifique Légendaire ou Mythique | magic reveal sparkle | rempli |
| `Research` | avancée terminée | level up success | son de secours |
| `EventAnnounce` | annonce d'un événement | countdown beep | vide |
| `EventStart` | début d'un événement | air horn start | vide |
| `EventEnd` | fin d'un événement | victory fanfare short | vide |
| `Flag` | drapeau capturé | flag capture | son de secours |
| `Reward` | récompense récupérée | reward chest open | vide |
| `SeasonTier` | palier du passe | level up chime | vide |
| `Premium` | passe premium acheté | fanfare celebration | vide |
| `NovaTalk` | voix de NOVA, une fois par phrase (tutoriel) | robot beep blip | rempli |
| `Diploma` | diplôme du tutoriel | fanfare win | vide |
| `CineWhoosh` | changement de plan des cinématiques | cinematic whoosh transition | vide |
| `CineTitle` | titre du jeu à la fin de la cinématique | cinematic impact boom | vide |
| `SleighBells` | traîneau du Père Noël (cinématique de saison) | sleigh bells | vide |
| `SantaLaugh` | « Ho ho ho ! » (cinématique de saison, Livraison du Père Noël) | santa claus ho ho ho | rempli |
| `Ambience` | ambiance de fond (en boucle, très bas) | space ambience wind loop | vide |

### Musiques (`Sounds.Music`)

| Emplacement | Quand |
|---|---|
| `Game` | en jeu, tout le temps (*Futuristic Electronica Downtempo Relax*) |
| `Arena` | pendant un mini-jeu de l'Arène, avec un fondu (*Running Faster A*) |
| `Christmas` | pendant la cinématique de la saison de Noël (*Santa's Sleigh*) |

Pour mettre tes propres bandes son : *Creator Dashboard > Créations > Développement > Audio > Importer*, ou dans Studio *Fenêtre > Gestionnaire de ressources > Importer*. Une fois la modération passée, copie l'identifiant et colle-le dans `id`. Une musique vide laisse jouer celle du jeu. Le réglage « Musique » du menu Réglages coupe tout.

### Textures (`src/shared/Textures.luau`)

Chaque emplacement remplace un matériau dans **tout** le jeu (pièces et terrain) et garde la couleur des pièces :
les textures fournies sont claires et neutres pour être teintées par chaque pièce. Elles se répètent sans
raccord. Tant qu'un emplacement est vide, le matériau Roblox d'origine reste.

**Avec les textures fournies** (dossier `assets/textures`) : 6 images de couleur et, en option, leurs
6 images de **relief** (`…-relief.png`). Le relief fait accrocher la lumière aux joints, aux rivets et aux grains
du sable : c'est ce qui donne le plus de réalisme.

1. Dans Studio : *Fenêtre > Gestionnaire de ressources > Importer*, puis choisis les images (plusieurs à la fois).
2. Clic droit sur une image importée > *Copier l'ID de la ressource*.
3. Colle l'ID de l'image de couleur dans `color` et celui du relief dans `normal`, pour chaque emplacement qui
   utilise ce fichier (`rbxassetid://…`).

| Couleur | Relief | Emplacements | Où dans le jeu |
|---|---|---|---|
| `sable.png` | `sable-relief.png` | `Sand`, `Sandstone` | sol de la planète (relief) |
| `roche.png` | `roche-relief.png` | `Rock`, `Ground` | rochers, aiguilles, montagnes |
| `coque.png` | `coque-relief.png` | `Plastic` | coque blanche des bâtiments et de la tour (panneaux, rivets) |
| `metal-brosse.png` | `metal-brosse-relief.png` | `Metal` | pièces en métal : tours de défense, machines, rails |
| `sol-hexagonal.png` | `sol-hexagonal-relief.png` | `DiamondPlate` | sols des bases, de la station, de l'Arène, allées |
| `beton.png` | `beton-relief.png` | `Concrete` | dalles sous les machines, sous-sol, fondations |

`studsPerTile` règle la taille d'une répétition ; `normal` (relief) est facultatif.

**Autre possibilité** : *Boîte à outils*, catégorie **Images**, avec les mots du champ `search` de chaque
emplacement. Prends une texture *seamless*, glisse-la sur une pièce et copie la propriété **Texture** du décalque
créé (c'est l'identifiant de l'image), puis supprime le décalque.

## Architecture

```
src/
├── first/                   → ReplicatedFirst : écran de chargement (lancé avant tout le reste)
├── shared/                  → ReplicatedStorage.Shared (serveur + client)
│   ├── Config.luau          réglages généraux
│   ├── Items.luau           catalogue des 52 constructions (dont défenses et tour), des 31 décorations + plan de la base
│   ├── Weapons.luau         les 5 armes et ce qui les débloque
│   ├── Gear.luau            armures et jet pack (et les avancées qui les débloquent)
│   ├── Events.luau          événements de l'Arène (horaires, modes, gagnants, bonus des champions)
│   ├── Rewards.luau         récompenses quotidiennes, de temps de jeu, de parrainage, bonus entre amis
│   ├── Research.luau        paquets, scientifiques, arbre des avancées
│   ├── Reports.luau         règles des rapports de bugs (longueur, délais, types)
│   ├── Themes.luau          thèmes de base (game passes décoratifs)
│   ├── Economy.luau         calculs purs : prix, multiplicateurs, revenus
│   ├── Monetization.luau    game passes et produits
│   ├── Format.luau          affichage des nombres (1.25K, 3.4M…)
│   ├── Net.luau             RemoteEvents
│   ├── Spaceships.luau      vaisseaux générés par code (posés au sol et dans le ciel)
│   ├── Intro.luau           cinématique de lancement (minutage, légendes, base filmée)
│   ├── DayNight.luau        cycle jour/nuit (durées, ambiances de l'aube, du jour, du crépuscule, de la nuit)
│   ├── SoftLight.luau       lumières douces (plafond d'intensité, lampes qui s'allument la nuit)
│   ├── Sounds.luau
│   └── Textures.luau
├── server/                  → ServerScriptService.Server
│   ├── Main.server.luau     démarrage
│   ├── Packages/ProfileStore.luau   sauvegarde (MadStudio, licence Apache 2.0)
│   └── Services/
│       ├── WorldBuilder     sol de planète, montagnes, lumière, Arène, station, 5 bases en arc, murs, coffres
│       ├── PlanetTerrain    sol en relief lisse (Terrain), rochers et aiguilles, neige de Noël
│       ├── PlanetSurface    sol en facettes (secours hors de Roblox)
│       ├── Soften           arêtes arrondies des bâtiments
│       ├── Detailing        matières réalistes, joints de panneaux, sable au pied des murs
│       ├── Realism          palette réaliste : couleurs sobres et usées, néons atténués
│       ├── ModelLibrary     modèles 3D générés par code
│       ├── DecorModels      modèles 3D des décorations (poste de garde, remparts, jardin…)
│       ├── IntroStage       base filmée par la cinématique de lancement (ReplicatedStorage.IntroStage)
│       ├── TowerModels      tour du QG : étages, salles, sous-sol (labo : cuves, hologramme), toit terrasse
│       ├── ElevatorService  ascenseur de la tour
│       ├── DataService      sauvegardes joueur et duo (verrou de session)
│       ├── PlotService      bases, équipes, invitations
│       ├── BaseService      achats, crédits, coffre, saut hyperespace
│       ├── CombatService    règles du combat (équipes, zone sûre, dégâts, éliminations, vengeance)
│       ├── WeaponService    armes des joueurs, tirs vérifiés par le serveur
│       ├── GearService      armures (points de vie) et jet pack (flammes) portés par les joueurs
│       ├── GearModels       modèles 3D des armures et du jet pack
│       ├── EventService     événements de l'Arène toutes les 30 min (dôme, scores, champions)
│       ├── RewardService    connexion quotidienne, temps de jeu, parrainage, bonus entre amis
│       ├── TitleService     titre au-dessus de la tête (champions, Ambassadeur, saison)
│       ├── SeasonService    passe de saison : étoiles, défis, paliers, calendrier, objets, achats et cadeaux
│       ├── SeasonDecor      décor de Noël sur la carte (sapins, sapin de l'Arène, guirlandes, neige, bonshommes de neige)
│       ├── DefenseService   barrières laser et tours de contrôle
│       ├── RaidService      coffre-fort, pillage, butin
│       ├── ArenaService     drapeau de l'Arène (sapin à Noël, masqué pendant les événements) et bonus de revenus
│       ├── FloorTiles       dallage et bandes de sécurité au sol des bases
│       ├── TravelService    boutons de téléportation « Ma base » et « Boutique »
│       ├── ThemeService     thèmes de base (Or, Glace, Lave, thèmes de saison)
│       ├── ThemeDecor       décor ajouté par un thème (Atelier du Père Noël)
│       ├── CosmeticService  Traînée cosmique et traînée de flocons
│       ├── ResearchService  recrutement, recherche, vol de science
│       ├── TutorialService  stations d'entraînement du tutoriel, drone pillard, diplôme
│       ├── ReportService    rapports de bugs et suggestions (vérification, droits)
│       ├── ReportStore      enregistrement des rapports (DataStore), lecture dans Studio
│       ├── ProductionService  foreuses, tapis, scanners, raffineries, revenus passifs
│       ├── MeteorService    météorites à récolter
│       ├── MonetizationService  passes et produits (ProcessReceipt)
│       ├── LeaderboardService   classement mondial du hub
│       ├── PlayerService    personnage, leaderstats, réglages
│       └── RateLimiter      anti-spam des RemoteEvents
└── client/                  → StarterPlayerScripts.Client
    ├── Main.client.luau
    ├── Controllers/         State, Audio (bruitages et musiques), Hud, Panels, LaunchIntro (cinématique de lancement), SeasonIntro (cinématique de saison), TutorialController (NOVA, diplôme), Notifications, Pads, Guide, Effects, PackOpening (ouverture des paquets), ReportPanel (menu Signaler), ChatTags, Weapons, Jetpack (vol et jauge), RewardsPanel (menu Récompenses), EventBanner (bandeau des événements), SeasonPanel (menu Saison), SkyController (ciel animé, traîneau et neige), DayNightController (cycle jour/nuit), Ambience (poussière, câbles, labo), FilmLook (mise au point et vignette), DustDevils (tourbillons de poussière)
    └── UI/                  Theme, Widgets, Preview (aperçus 3D), Actors (personnages des cinématiques), CinemaFx (effets de cinéma)
```

**Sécurité** : toute l'économie est calculée par le serveur. Le client ne fait qu'afficher les attributs
répliqués (`Credits`, `IncomePerSec`…). Chaque RemoteEvent est vérifié (type, droits, fréquence),
les cristaux restent sous l'autorité physique du serveur, et les achats se font en marchant sur
les boutons (détection côté serveur, réservée aux membres de l'équipe).
Pour les tirs, le client envoie seulement « je tire avec telle arme vers tel point » : le serveur vérifie
que l'arme est débloquée et en main, la cadence et la zone sûre, puis lance lui-même le rayon.

## Développer avec Rojo (optionnel)

Le code source vit dans `src/` ; le fichier `.rbxl` est généré à partir de lui.

```bash
rojo build default.project.json -o build/BaseSpatialeTycoon.rbxl   # régénérer le place
rojo serve                                                          # synchro en direct avec Studio (plugin Rojo)
lune run tests/run.luau                                             # tests de l'économie et du plan
lune run tests/smoke.luau                                           # génère le monde + toute l'interface avec les vraies classes Roblox
lune run tests/combat.luau                                          # simule coffre, pillage, drapeau, tours, armes et recherche côté serveur
lune run tools/plan.luau                                            # régénérer docs/plan-base.svg, docs/plan-tour.svg et docs/plan-carte.svg
```

⚠️ Si tu modifies les scripts directement dans Studio, ces changements ne sont pas reportés dans `src/`.
Choisis l'un ou l'autre (ou utilise `rojo serve` pour travailler dans les fichiers).

## État actuel

- ✅ Code complet, vérifié par l'analyseur de types Luau (définitions Roblox) et compilé avec Rojo.
- ✅ 14 950+ vérifications automatiques : économie, formatage, carte et plan sans chevauchement, armes,
  paquets (20 000 tirages comparés aux chances affichées), arbre des avancées, progression complète.
- ✅ Test de fumée : le monde (Arène, station, 5 bases, tous les bâtiments, tours, barrières et décorations) et toute
  l'interface sont construits avec les vraies classes Roblox (via Lune) — chaque propriété utilisée est validée.
- ✅ Simulation côté serveur (520+ vérifications) : coffre, pillage, butin rendu à la mort, téléportation,
  thèmes, pack de départ, largage, vengeance,
  drapeau, barrières, tours, armes, armures, jet pack, événements de l'Arène, Livraison du Père Noël, passe de saison (défis, paliers, achats, cadeaux, fin de saison), récompenses et parrainage, tutoriel complet (étapes, coffre, drone, paquet, diplôme, prime unique), cadence de tir, recrutement, postes de recherche, ascenseur, recherche et vol de science.
- ⚠️ **Pas encore testé en jeu dans Roblox Studio** (impossible depuis cet environnement) : la physique,
  la visée, la prise en main des armes et le ressenti du combat sont à vérifier. Fais un test à 2-3 joueurs
  et signale-moi les erreurs de la fenêtre *Sortie* (Output) pour que je les corrige.
