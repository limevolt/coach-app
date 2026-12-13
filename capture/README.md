# Capturer un mouvement (issue #217)

Outil du Mac, jamais compilé dans l'app : il tire le squelette 3D d'une vidéo d'exercice pour en
faire une animation fidèle, au lieu de la dessiner à la main.

## Utilisation
1. Filme l'exercice avec l'iPhone : **de profil**, corps entier dans l'image (pieds et tête compris),
   bonne lumière, une seule personne, fond simple, 2 à 3 répétitions propres.
2. Copie la vidéo dans `perso/capture/` à la racine du dépôt (le dossier est créé au premier lancement).
3. Double-clique `capture/Capturer un mouvement.command`. Il faut macOS 14 et Xcode.
4. Les fichiers `.json` sortent dans `perso/capture/sortie/` et la page `apercu.html` s'ouvre :
   glisse un `.json` dedans pour voir le squelette bouger (profil, face, 3/4, vitesse).

## Vie privée
- La vidéo reste sur le Mac. `perso/` est dans `.gitignore` : rien n'est envoyé sur GitHub.
- Le `.json` ne contient que la position de 17 articulations ~15 fois par seconde (et une taille estimée
  du corps) : ni image ni visage. Avant de l'intégrer à l'app (dépôt public), le propriétaire décide
  s'il accepte de publier ce mouvement ; on retire alors la taille estimée.

## Format du fichier
`imagesParSeconde`, `tailleCorps` (m), `articulations` (17 noms), `images` : une entrée par image,
17 points `[x, y, z]` en mètres par rapport au bassin (y vers le haut), `[]` si l'articulation
n'est pas vue, `null` si personne n'est détecté. Lissage léger sur 3 images.
