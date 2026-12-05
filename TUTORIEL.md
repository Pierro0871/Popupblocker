# Tutoriel du Bloqueur

Ce guide explique pas à pas comment installer et utiliser le Bloqueur sous Windows.

## Sommaire

1. [Installer le programme](#1-installer-le-programme)
2. [La fenêtre principale](#2-la-fenêtre-principale)
3. [Bloquer une popup](#3-bloquer-une-popup)
4. [Couper Internet à une application](#4-couper-internet-à-une-application)
5. [Couper Internet à tout Adobe](#5-couper-internet-à-tout-adobe)
6. [Interdire le lancement d'une application](#6-interdire-le-lancement-dune-application)
7. [Gérer le démarrage de Windows](#7-gérer-le-démarrage-de-windows)
8. [Mettre en pause](#8-mettre-en-pause)
9. [Les options](#9-les-options)
10. [Historique, export et import](#10-historique-export-et-import)
11. [Mettre à jour](#11-mettre-à-jour)
12. [Problèmes fréquents](#12-problèmes-fréquents)

---

## 1. Installer le programme

1. Sur cette page GitHub, clique sur le bouton vert **Code**, puis **Download ZIP**.
2. Décompresse le fichier ZIP dans un dossier qui ne bougera plus, par exemple `Documents\Bloqueur`.
3. Double-clique sur **`Lancer Bloqueur.bat`**.
4. Windows demande l'autorisation administrateur : clique sur **Oui**. Elle est nécessaire pour utiliser le Pare-feu.

> Si Windows affiche « Windows a protégé votre ordinateur », clique sur **Informations complémentaires**, puis **Exécuter quand même**.

Au premier lancement, le programme propose de **s'installer dans son propre dossier** : `C:\Program Files\Bloqueur`. Réponds **Oui** :
- le programme et tes réglages y sont copiés ;
- un raccourci **Bloqueur** est créé sur le Bureau et dans le menu Démarrer ;
- tu peux ensuite supprimer le dossier où tu avais décompressé le ZIP (par exemple dans Téléchargements).

Réponds **Non** pour le garder là où il est : la question ne sera plus posée.

Le programme se range près de l'horloge, sous la forme d'une **icône bouclier**. Si tu fermes la fenêtre, il continue de tourner. Pour l'arrêter : clic droit sur le bouclier, puis **Quitter**.

## 2. La fenêtre principale

Chaque ligne correspond à une application que tu as réglée :

| Colonne | Rôle |
|---|---|
| **Application** | Nom du programme (son processus) |
| **Popups bloquées** | Les popups fermées automatiquement pour cette appli |
| **Programme** | Le fichier `.exe` de l'appli |
| **Bloquer Internet** | Case cochée = l'appli n'a plus accès à Internet |
| **Bloquer lancement** | Case cochée = l'appli est fermée dès qu'elle s'ouvre |

Double-clique sur une ligne pour tout modifier.

## 3. Bloquer une popup

1. Fais apparaître la popup que tu veux bloquer.
2. Clique sur **Bloquer une popup ouverte**.
3. La liste affiche toutes les fenêtres ouvertes. Sélectionne **la popup**, pas la fenêtre principale de l'appli.
   - En général, la popup est plus petite (voir la colonne **Taille**).
   - En cas de doute : ferme la liste, ferme la popup et rouvre la liste. La ligne qui a disparu est la popup.
4. Double-clique dessus. Garde seulement un mot qui n'apparaît que dans le titre de la popup (par exemple « Mise à jour »).
5. Clique sur **OK**. Dès qu'une fenêtre de cette appli contient ce mot dans son titre, elle sera fermée.

**La popup n'a pas de titre ?** Le programme remplit alors le **type de fenêtre** (sa classe) à la place.

**Chez Adobe**, beaucoup de popups (licence, connexion, nouveautés) viennent de **Adobe Desktop Service** ou **Creative Cloud**, et pas de l'application elle-même. Cherche donc aussi ces lignes dans la liste.

> L'option **Ne jamais fermer la fenêtre principale d'une appli** (activée par défaut) empêche de fermer l'appli elle-même par erreur.

## 4. Couper Internet à une application

- Coche la case **Bloquer Internet** sur la ligne de l'application.
- Si l'appli n'est pas encore dans la liste : **Ajouter une application**, choisis-la, puis coche **Couper Internet à cette application**.
- Pour rendre Internet, il suffit de décocher la case.

Le blocage passe par le **Pare-feu Windows**. Il reste actif même quand le Bloqueur est fermé, et après un redémarrage.

> Certaines applis utilisent plusieurs programmes (outil de mise à jour, processus d'aide). Ajoute-les aussi, ou utilise la fonction suivante pour Adobe.

## 5. Couper Internet à tout Adobe

Menu **Outils > Couper Internet à tout Adobe**.

Le programme trouve tous les `.exe` des dossiers Adobe et leur coupe Internet d'un coup. Le panneau de droite indique combien de programmes sont bloqués.

Pour revenir en arrière : **Outils > Rendre Internet à tout Adobe**.

> ⚠️ Adobe peut alors ne plus vérifier ta licence ni te connecter à ton compte.

## 6. Interdire le lancement d'une application

Coche **Bloquer lancement** sur la ligne d'une application. Elle sera fermée dès qu'elle s'ouvre (vérification chaque seconde).

C'est pratique pour les outils qui reviennent sans cesse : « Crash Reporter », outils de mise à jour, etc.

## 7. Gérer le démarrage de Windows

Clique sur **Démarrage de Windows...**. Trois onglets sont disponibles :

| Onglet | Contenu | Décocher = |
|---|---|---|
| **Applications** | Ce qui se lance à l'ouverture de session (comme le Gestionnaire des tâches) | Ne se lance plus au démarrage |
| **Services** | Services installés par des logiciels (hors Windows) | Service désactivé et arrêté |
| **Tâches planifiées** | Tâches des logiciels (mises à jour Adobe, Google...) | Tâche désactivée |

Tout se rétablit en recochant la case. **Ouvrir l'emplacement** montre le programme concerné dans l'Explorateur.

> ⚠️ Dans l'onglet **Services**, ne désactive que ce que tu connais. Évite les pilotes, l'antivirus, l'audio, etc.

## 8. Mettre en pause

Bouton **Pause...** (ou clic droit sur le bouclier) : **15 minutes** ou **1 heure**.

Pendant la pause, **plus rien n'est bloqué** : Internet revient pour toutes les applis, et les popups et lancements ne sont plus bloqués. Tout reprend automatiquement à la fin, ou tout de suite avec **Reprendre maintenant**.

C'est utile, par exemple, pour activer une licence ou faire une mise à jour.

## 9. Les options

Menu **Options** :

- **Ne jamais fermer la fenêtre principale d'une appli** : protection contre les règles trop larges.
- **Lancer le Bloqueur avec Windows** : le programme démarre tout seul, discrètement près de l'horloge, sans demande administrateur.
- **Vérifier les mises à jour au lancement** : une notification te prévient quand une nouvelle version est disponible.
- **Thème sombre**.

## 10. Historique, export et import

- **Outils > Historique...** : la liste des popups bloquées, des applis fermées et des changements, avec la date et l'heure.
- **Fichier > Exporter les réglages...** : sauvegarde tes réglages dans un fichier `.json`.
- **Fichier > Importer des réglages...** : recharge un fichier exporté, par exemple sur un autre PC. Les blocages Internet sont appliqués automatiquement.

Tes réglages se trouvent dans `config.json`, à côté du programme. Ce fichier n'est jamais remplacé par une mise à jour.

## 11. Mettre à jour

Clique sur **Mise à jour**, ou sur la notification. Le programme télécharge la dernière version depuis ce dépôt, garde l'ancienne en `.bak` et redémarre. Tes réglages sont conservés.

## 12. Problèmes fréquents

| Problème | Solution |
|---|---|
| Rien ne se lance | Lance `Lancer Bloqueur.bat` et accepte la demande administrateur. Regarde le fichier `erreur.log` dans le dossier. |
| « Le Bloqueur est déjà lancé » | Il tourne déjà : double-clique sur le bouclier près de l'horloge. |
| Une popup n'apparaît pas dans la liste | Elle est peut-être dessinée à l'intérieur de l'appli (ce n'est pas une vraie fenêtre) : impossible de la fermer de cette façon. Regarde aussi les lignes Adobe Desktop Service / Creative Cloud. |
| L'appli elle-même se ferme | La règle correspond aussi à la fenêtre principale. Garde l'option de protection activée, et choisis un mot propre à la popup. |
| Une appli n'a plus Internet sans raison | Vérifie la colonne **Bloquer Internet**, puis **Outils > Rendre Internet à tout Adobe**. |
| Une erreur s'affiche | Envoie le contenu de `erreur.log` (dans le dossier du programme). |
