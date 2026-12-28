# WORKFLOW.md — app Coach

> Façon de travailler, commune à toutes les conversations Claude (écrites ou vocales).
> Ce fichier est aussi dans les fichiers du projet Claude « Coach – développement ».
> Toute nouvelle décision sur la méthode est notée ici, dans les deux copies.
>
> Chaque section est marquée **[générique]** (réutilisable telle quelle pour une autre app)
> ou **[Coach]** (propre à cette app). Objectif : en faire un jour un modèle pour de nouvelles
> apps (voir l'issue « Exporter le workflow en modèle réutilisable »).

## Qui fait quoi [générique]

- **Le propriétaire de l'app** teste l'app pendant ses séances, donne ses retours et valide les maquettes. Il ne relit pas le code.
- **Claude en conversation écrite** a accès au dépôt. Il crée les issues, code, ouvre les pull requests et les fusionne lui-même (choix du propriétaire, 25/11/2026).
- **Claude Code sur le Mac** (depuis le 23/12/2026) : même rôle que la conversation écrite, avec en plus Xcode et les simulateurs iPhone et montre. Il compile, lance les tests et prend les captures sur le Mac avant de pousser. Le propriétaire le suit depuis son téléphone (contrôle à distance) : le Mac reste allumé.
- **Claude en vocal** n'a pas toujours accès à GitHub. Il recueille les retours, les classe et prépare un texte à coller dans une conversation écrite.
- **CodeRabbit** (ajouté le 30/11/2026) : robot de relecture installé sur le dépôt, réglé par `.coderabbit.yaml`. Il commente automatiquement chaque pull request. Claude lit ses remarques et les traite (voir « Cycle de développement », étape 7).
- Il n'y a pas d'autre outil : tout passe par les conversations Claude du projet.

## Règle n° 1 : les GitHub Issues sont la seule source [générique]

- Tout bug, toute idée et toute décision vit dans une issue, pas dans un document à part.
- Avant de créer une issue, chercher si elle existe déjà. Si oui, ajouter un commentaire avec ce qui est nouveau.
- Étiquettes : `bug` ou `enhancement`, plus `iPhone`, `Montre` ou `Design`. Priorité (décidé le 15/12/2026, comme sur Jira) : `priorité bloquante` quand un problème empêche d'utiliser l'app ou de faire une séance (à prendre en premier), `priorité haute` pour les prochaines fonctionnalités à faire, rien pour « quand on peut », `priorité basse` pour ce qui n'est pas urgent. Ajouter `en cours` quand le travail a commencé, `à retester` quand un bug est peut-être déjà corrigé, et `attend ta réponse` quand une question attend le propriétaire (voir plus bas).
- `obsolète` : issue déjà corrigée, remplacée par une autre ou en double. Claude ajoute l'étiquette et un commentaire court (pourquoi, avec le lien vers la PR ou l'issue qui la remplace), sans fermer l'issue : c'est le propriétaire qui la ferme.
- **Toute nouvelle issue : demander au propriétaire sa priorité et sa colonne** (décidé le 13/12/2026), en une
  question courte avec une recommandation : priorité **bloquante**, **haute**, **normale** ou **basse**, et colonne
  **À analyser** (à creuser d'abord) ou **À faire** (prête). La réponse devient des étiquettes (`priorité bloquante`,
  `priorité haute`, rien, `priorité basse` ; `à analyser` ou rien), que le tableau suit. Sans réponse dans la conversation, mettre la
  recommandation et ajouter la question dans l'issue avec `attend ta réponse`.
- Une issue de bug dit toujours : ce qui s'est passé, ce qui était attendu, et comment le reproduire. Sans données personnelles (voir `CLAUDE.md`).

## Questions au propriétaire : jamais seulement dans un chat [générique]

Décidé le 12/12/2026 : une question laissée au fond d'une conversation se perd (#1 est resté une semaine
bloqué sur trois questions). Les questions vivent donc dans les issues, comme tout le reste.

- **Poser** : dès qu'une conversation attend une réponse ou une validation du propriétaire (décision,
  maquette, essai), elle écrit la question en commentaire dans l'issue concernée (titre « **Question pour
  le propriétaire** », questions numérotées, avec sa recommandation), puis ajoute l'étiquette
  `attend ta réponse`. La carte passe dans la colonne **À toi** du tableau. Sans accès au dépôt (vocal),
  elle le met dans le texte à coller.
- **Au début de chaque conversation** (écrite ou vocale avec accès au dépôt) : lister les issues ouvertes
  `attend ta réponse` et commencer par « N questions t'attendent », avec pour chacune une ligne : le sujet,
  la question en une phrase et le lien direct vers le commentaire de l'issue. Le propriétaire peut répondre
  dans cette conversation ou n'importe quelle autre : la réponse part en commentaire dans l'issue.
- **Répondre** : la conversation qui reçoit la réponse la note en commentaire (« Décisions du propriétaire »).
  Elle ne retire `attend ta réponse` que quand **toutes** les questions de l'issue ont leur réponse (sinon elle
  redit celles qui restent), puis reprend le travail (ou ajoute `en cours`).
- Les questions ne vivent qu'une fois : pas de copie dans un autre document.

## Tableau de bord [générique]

Deux endroits, chacun mis à jour sans effort manuel.

### Tickets : le tableau GitHub « Coach App »

- Tableau GitHub Projects (privé) relié au dépôt. Colonnes : **À analyser**, **À faire**, **À toi**, **En cours**, **À tester par moi**, **À fusionner**, **Fait**, **Annulé**.
- Les cartes se rangent toutes seules grâce à l'action `.github/workflows/tableau.yml` (script `.github/scripts/tableau.js`, jeton `PROJECT_TOKEN` dans les secrets du dépôt), d'après l'état et les étiquettes, la première règle qui s'applique gagnant :
  1. pull request ouverte → À fusionner (brouillon → En cours) ; fermée ou fusionnée → Fait ;
  2. `obsolète`, ou issue fermée comme « non prévue » ou en double → **Annulé** ; autre issue fermée → Fait ;
  3. `attend ta réponse` → À toi ;
  4. `à retester` → À tester par moi ;
  5. `en cours`, ou une PR ouverte qui la ferme → En cours ;
  6. `à analyser` → À analyser : idée lancée par le propriétaire, à creuser avant de la faire (décidé le 13/12/2026) ;
  7. sinon → À faire.
- **Priorité** : champ « Priorité » du tableau (Bloquante, Haute, Normale, Basse), rempli d'après les étiquettes
  `priorité bloquante` / `priorité haute` / `priorité basse` (sinon Normale). Dans chaque colonne, les cartes sont
  rangées Bloquante, Haute, Normale, puis Basse, et à priorité égale de la plus ancienne à la plus récente. Les vues du tableau restent
  **sans tri** (« No sorting ») : un tri choisi dans la vue remplace cet ordre.
- Toute issue ouverte a sa carte dans une colonne : chaque rangement repasse sur tout le tableau (à chaque
  changement d'issue et toutes les heures), ajoute les issues absentes et désarchive celles qui avaient été archivées.
- **Le propriétaire peut ranger à la main dans « Fait » ou « Annulé »** (décidé le 13/12/2026, #226) : au passage suivant (toutes les heures, ou au prochain changement d'issue ; les passages programmés de GitHub peuvent prendre du retard), l'issue est fermée (terminée, ou non prévue pour « Annulé »), son étiquette `à retester` retirée, avec un commentaire au nom de « github-actions » ; la carte reste où il l'a mise. C'est la façon la plus simple de valider un retest réussi. Une issue `obsolète` rangée dans « Annulé » par le script n'est pas fermée pour autant, et un déplacement suivi d'un changement d'étiquette de l'issue avant le passage suivant est ignoré (la carte revient). La fermeture utilise le jeton automatique du dépôt (permission `issues: write` dans `tableau.yml`) : `PROJECT_TOKEN` n'a besoin que de la case « project ».
- Les autres déplacements à la main ne tiennent pas : la carte revient dans la colonne que donnent ses étiquettes. Les conversations Claude n'ont pas accès au tableau lui-même (permission séparée du dépôt) : pour déplacer une carte, Claude change l'étiquette.
- Lancement manuel (onglet Actions → « Tableau GitHub » → Run workflow) : range tout le tableau d'un coup.
- Automatismes intégrés du tableau (menu Workflows) : garder « Auto-add to project », « Item closed », « Item reopened », « Pull request linked to issue », « Pull request merged » ; éteindre « Item added to project » et « Auto-close issue ».
- Le détail reste dans chaque issue : ce que le propriétaire doit faire y est écrit en commentaire.

### Conversations : la page « Coach · tableau de bord »

- Page claude.ai privée au propriétaire : https://claude.ai/artifact/P8tSx7QD6HQc5EeKWXzr2D, onglet « Conversations ». Une ligne par conversation du projet, « Attend ta réponse » ou « Terminée », avec « À toi » (ce que le propriétaire doit répondre ou faire) et « Fait » (ce qu'elle a produit).
- Données dans le bloc `<script id="data">` de la page, liste `convs` : `u` (lien), `t` (titre), `d` (date AAAA-MM-JJ), `st` (`wait` ou `done`), `toi`, `fait`. Modifier ces lignes avec l'outil d'artefact (`edit_version`, après lecture de la version), sans toucher au reste de la page.
- **Mise à jour automatique** : une tâche programmée (« Tableau de bord : conversations ») repasse chaque soir à 20 h 57 sur les conversations du jour et met la liste à jour.
- En plus, chaque conversation met sa propre ligne à jour avant de finir quand elle le peut. `wait` si elle se termine sur une question ou une validation attendue (maquette, PR à fusionner, essai), `done` sinon. Quand elle règle ce qu'une autre conversation attendait, elle passe aussi la ligne de l'autre en `done`.
- L'onglet « Tickets » de la page est retiré une fois le tableau GitHub en place.
- Même règle de vie privée que partout : décrire l'app, jamais la vie du propriétaire.

## Après chaque séance : le retour [générique]

(Pour une autre app : « séance » = « utilisation réelle de l'app ».)

1. Le propriétaire raconte son test, à l'écrit ou en vocal.
2. Claude résume chaque point en une phrase et le relie à une issue existante ou nouvelle.
3. Sans accès au dépôt, Claude donne à la fin un texte prêt à coller dans une conversation écrite.
4. Avec accès, Claude crée ou commente directement les issues, puis donne leur liste.

## Cycle de développement [générique]

1. **Choisir un lot** : quelques issues liées, en commençant par `priorité bloquante`, puis `priorité haute`. Leur mettre l'étiquette `en cours`.
2. **Pour un écran** : maquette en amont du code (détail dans `DESIGN.md`) :
   1. Claude propose une maquette selon `DESIGN.md` ;
   2. l'agent `design-reviewer` la critique (mode « maquette ») comme un designer Apple expérimenté ;
   3. Claude corrige la maquette, puis la montre au propriétaire avec les remarques restantes ;
   4. le propriétaire valide. On ne code rien avant.
3. **Coder sur une branche**, en suivant `CLAUDE.md` (vie privée, conventions, composants partagés). Jamais de push direct sur `main`.
4. **Un test automatique pour chaque bug corrigé**, pour qu'il ne revienne pas.
   Le banc d'essai (`CoachTests/AthleteLifeTests.swift`, #165) fait vivre 12 semaines à une équipe de sportifs fictifs à
   chaque compilation : une règle du coach qui change se mesure avant et après.
   Avec Claude Code sur le Mac : compiler l'iPhone et la montre et lancer les tests unitaires **en local** avant chaque push
   (mêmes commandes que `.github/workflows/build.yml`). Pour un écran, captures dans le simulateur avec le test
   `CoachCaptures` (mode démo, audit d'accessibilité compris), regardées et corrigées en local, montrées au propriétaire
   dans la conversation. Une fois le code prêt, un seul build `[captures]` sur GitHub fournit les images de la PR
   (`DESIGN.md`).
5. **Relecture par des agents indépendants**, qui n'ont pas écrit le code :
   - `code-reviewer` : logique, cas limites, régressions, tests, respect de `CLAUDE.md`, cohérence iPhone ↔ montre ;
   - `design-reviewer` (mode « conformité ») : vérifie seulement que les captures correspondent à la maquette validée et que le rendu réel tient (texte coupé, grand texte, petits écrans, contraste). Pas de nouvelle critique du design.
   - `coach-reviewer` [Coach], dès qu'un lot touche le moteur de coaching (`Coach/Engine/`) : relit les décisions d'entraînement comme un entraîneur (sécurité, règles décidées, sportifs fictifs) et propose des règles pour améliorer le coach.
6. **Pull request** : ce qui change, les issues fermées, le résultat des relectures et ce que le propriétaire doit tester.
7. **Relecture CodeRabbit, puis itérations** (depuis le 30/11/2026) :
   1. **Attendre son avis** : CodeRabbit commente tout seul quelques minutes après l'ouverture de la PR (auteur `coderabbitai[bot]`). Claude vérifie toutes les 2–3 minutes (`gh api repos/limevolt/coach-app/pulls/<n>/reviews`, `.../pulls/<n>/comments` et `.../issues/<n>/comments`), 15 minutes au plus. L'avis est arrivé quand son commentaire de résumé contient le numéro du dernier commit poussé ; « No actionable comments » = rien à corriger (dans ce cas, il ne poste pas de review formelle). Sans avis au bout de 15 minutes, il écrit `@coderabbitai review` dans la PR et attend encore une fois ; toujours rien → il le note dans la PR et continue sans.
   2. **Trier chaque remarque** : à corriger (bug, cas limite, test manquant, entorse à `CLAUDE.md`) ou à écarter (goût personnel, contraire à `CLAUDE.md`/`DESIGN.md` ou à une décision notée dans une issue, faux positif). Les remarques « nitpick » ne se corrigent que si c'est trivial.
   3. **Corriger en un seul push** sur la même branche, toutes les remarques retenues d'un coup (règle « Économiser les compilations » : `[skip ci]` si seuls la doc ou les réglages changent).
   4. **Répondre à chaque remarque** dans son fil : « Corrigé dans <commit> » ou une phrase expliquant pourquoi on ne la suit pas, puis marquer le fil résolu (`POST .../pulls/<n>/ccr/comments/<id>/resolve`). Toujours sans donnée personnelle : les échanges avec CodeRabbit sont publics.
   5. **Recommencer** : CodeRabbit relit tout seul les nouveaux commits. On reprend en 7.1, **deux tours de corrections au plus** ; au-delà, les remarques restantes non bloquantes partent dans une issue.
   6. Une remarque de CodeRabbit sur la vie privée (donnée réelle, nom, e-mail…) est toujours bloquante.
8. **Version de test sur TestFlight, avant la fusion** (décidé le 23/12/2026) : quand le propriétaire doit sentir le changement
   (écran, séance, montre), Claude envoie la branche sur TestFlight (`gh workflow run testflight.yml --ref <branche>`) et le
   prévient : numéro de version, quoi tester, sur quelle issue répondre. Le propriétaire teste où qu'il soit, puis dit
   « c'est bon » ou ce qui ne va pas. Les envois passent un par un dans une seule file (`testflight.yml`) : une version
   de test n'annule jamais l'envoi de `main` en attente. Une branche plus ancienne que ce réglage récupère d'abord `main`. Les corrections repartent sur la même branche, puis sur TestFlight. Une seule version
   est installée à la fois : si une version de test gêne avant une séance, TestFlight permet de réinstaller la précédente.
   Si GitHub n'a aucune machine Mac libre, l'envoi se redemande tout seul (job « relance »). Claude suit chaque envoi
   jusqu'au bout et prévient le propriétaire quand la version est installable, ou si elle est bloquée.
   Changement sans effet visible (doc, réglages, interne) : pas de version de test.
9. **Fusion sur `main` par Claude** (il ne relit pas le code, choix du 25/11/2026), dès que la compilation est verte, que les remarques bloquantes des relectures (agents et CodeRabbit) sont corrigées, que chaque remarque CodeRabbit a une réponse et, s'il y a eu une version de test, que le propriétaire a validé la dernière (son « c'est bon » porte sur le numéro de version qui correspond au dernier commit de code de la branche). On attend aussi le propriétaire pour un écran dont la maquette n'a pas été validée, ou un doute sur la vie privée. Les issues passent en `à retester` (retirer `en cours`) ; celles déjà testées sur la version de test peuvent être fermées.
10. **Prévenir le propriétaire** quand la version de `main` est sur TestFlight (workflow « TestFlight », #89) : c'est la version de séance.
    Toujours donner le numéro de version (« build 57 ») d'une version de test comme d'une version de séance.

## Économiser les compilations [générique]

- Sur le Mac, compiler et tester en local d'abord : GitHub ne sert plus à découvrir les erreurs.
- Regrouper les correctifs : une compilation par lot, pas une par correction. Les corrections demandées par CodeRabbit partent en un seul push par tour.
- `[skip ci]` pour les changements qui ne touchent que la doc ou les règles.
- `[captures]` seulement quand l'interface change, une fois le code prêt.
- Ne pas pousser pendant que des captures tournent.
- Le dépôt est public depuis le 18/11/2026 : les compilations sont gratuites, mais restent longues. Grouper reste la règle. (L'action du tableau est un petit travail de quelques secondes, sans compilation.)

## Avant le sport : vérification en deux minutes [Coach]

1. Installer la version de séance : dans l'app TestFlight › Coach, comparer le numéro proposé avec celui de la dernière
   version de séance annoncé par Claude. Même numéro : « Mettre à jour » (la montre suit). Sinon, prendre ce numéro
   dans « Builds précédents ».
2. Sur l'iPhone, ouvrir la semaine, choisir la séance du jour et appuyer sur « Démarrer ».
3. Sur la montre, vérifier que la séance arrive prête et ne démarre qu'après un seul « Commencer ».
4. Si ça bloque, noter ce qu'on voit (photo de l'écran si possible) pour le retour d'après séance.

## Rendre le coach plus intelligent, lot après lot [Coach]

- Objectif permanent (décision du 06/12/2026) : le coach doit devenir de plus en plus performant. Il apprend des données publiques (risque de blessure, #166) et de chaque utilisateur, sur son appareil (progression, #168) ; les règles fixes restent seulement comme garde-fous de sécurité.
- Toute idée d'amélioration du coach va dans la feuille de route #169 (ou dans une issue liée), même si elle n'est pas prioritaire.
- À chaque lot qui touche `Coach/Engine/`, regarder si un point de #169 peut avancer en même temps, sans grossir le lot.
- Les explications et décisions prises en discussion sont notées en commentaire de l'issue concernée, pour garder la trace.

## Début et fin de conversation [générique]

- **Au début** : relire `WORKFLOW.md`, `CLAUDE.md` et `DESIGN.md` ; **d'abord les questions en attente**
  (`gh api --paginate "repos/limevolt/coach-app/issues?labels=attend%20ta%20r%C3%A9ponse&state=open&per_page=100"` : « N questions
  t'attendent », une ligne et un lien par question) ; puis les issues ouvertes `priorité bloquante` et `priorité haute`, et rappeler en
  une phrase où on en est.
- **À la fin** : mettre à jour les issues touchées et leurs étiquettes (le tableau GitHub suit). Une conversation
  qui se termine sur une question n'est jamais finie sans l'étiquette `attend ta réponse` sur l'issue. Noter ici
  toute nouvelle décision sur la façon de travailler.

## En attente [générique]

- Colonne **À toi** : à ajouter au tableau GitHub par le propriétaire (Status → nouvelle option « À toi »).
  En attendant, les cartes `attend ta réponse` restent dans « À faire ».
- Tableau GitHub : action fusionnée (#103) et étiquette `en cours` créée. Reste au propriétaire : vérifier le secret `PROJECT_TOKEN`, lancer le premier rangement (onglet Actions → « Tableau GitHub » → Run workflow), puis retirer l'onglet Tickets de la page.
- Exporter ce workflow en modèle réutilisable (dépôt modèle + skill « nouvelle app »), une fois la méthode stable.
