// BadgeCatalog.swift — les 200 badges (#220) : 26 familles à paliers et 13 secrets.
// Une table, rien d'autre : le calcul est dans BadgeEngine.swift, le dessin dans Coach/Progress/BadgeView.swift.
// Un identifiant (« km-750 ») est écrit dans badges.json chez chacun : ne jamais le changer.

import Foundation

/// Finition d'un badge, de la plus courante à la plus rare.
enum BadgeFinish: Int, Comparable, CaseIterable {
    case mat = 1, striped, double, notched, night, shine
    static func < (a: BadgeFinish, b: BadgeFinish) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .mat: "Mat"
        case .striped: "Rayé"
        case .double: "Double"
        case .notched: "Cranté"
        case .night: "Nuit"
        case .shine: "Éclat"
        }
    }
}

enum BadgeGroup: String, CaseIterable, Identifiable {
    case run = "Course", strength = "Renfo", rhythm = "Rythme", rest = "Repos", secret = "Secrets"
    var id: String { rawValue }
}

struct Badge: Identifiable, Hashable {
    let id: String
    let name: String
    /// La phrase du coach, une fois gagné.
    let phrase: String
    let finish: BadgeFinish
    let symbol: String
    /// Famille ; nil pour un secret.
    var family: BadgeFamily.ID?
    /// Nombre à atteindre ; 1 pour un secret.
    var target: Double = 1
}

struct BadgeFamily: Identifiable {
    enum ID: String, CaseIterable, Codable {
        case km, foot, longue, test, gain, course, escalier, renfo, pompe
        case trac, gainage, defi, round, serie, active, parfaite, seance, heure
        case plan, moment, retour, repos, leger, calme, sports, mini
    }

    let id: ID
    let name: String
    let group: BadgeGroup
    /// « footing facile », « footings faciles »
    let one: String
    let many: String
    let badges: [Badge]

    fileprivate init(_ id: ID, _ name: String, _ group: BadgeGroup, _ symbol: String, _ one: String, _ many: String,
                     _ steps: [(Double, String, String, BadgeFinish)]) {
        self.id = id
        self.name = name
        self.group = group
        self.one = one
        self.many = many
        badges = steps.map {
            Badge(id: "\(id.rawValue)-\(Int($0.0))", name: $0.1, phrase: $0.2, finish: $0.3, symbol: symbol, family: id, target: $0.0)
        }
    }
}

enum BadgeCatalog {
    static let families: [BadgeFamily] = [
        BadgeFamily(.km, "Kilomètres", .run, "road.lanes", "km", "km", [
            (5, "Mise en route", "Cinq kilomètres. La route est ouverte.", .mat),
            (10, "Deux chiffres", "Dix kilomètres au compteur.", .mat),
            (25, "Bonne foulée", "25 km. Tu trouves ta foulée.", .striped),
            (42.2, "Marathon cumulé", "La distance d'un marathon, à ton rythme.", .striped),
            (100, "Trois chiffres", "100 km. Ça commence à compter.", .striped),
            (180, "Grande boucle", "180 km. Un sacré tour, déjà.", .double),
            (250, "Tour de pays", "250 km. On te suit sur une carte.", .double),
            (500, "Grand rouleur", "500 km. Tes chaussures s'en souviennent.", .notched),
            (750, "Au long cours", "750 km. Tu cours loin, et longtemps.", .notched),
            (1000, "Mille bornes", "1 000 km. Quatre chiffres, un par un.", .notched),
            (1500, "Grande traversée", "1 500 km. Une frontière, puis une autre.", .night),
            (2000, "Route sans fin", "2 000 km. Et la route continue.", .night),
            (3000, "Autre climat", "3 000 km. De quoi changer de climat.", .night),
            (4000, "Côte à côte", "4 000 km. Presque un continent.", .shine),
            (5000, "Bout du monde", "5 000 km. Peu de gens vont jusque-là.", .shine)
        ]),
        BadgeFamily(.foot, "Footings faciles", .run, "figure.run", "footing facile", "footings faciles", [
            (5, "À l'aise", "Cinq footings faciles. Tu sais y aller doucement.", .mat),
            (10, "Fond de caisse", "Dix footings faciles. Ton moteur tourne.", .striped),
            (25, "Diesel", "25 footings faciles. Ça chauffe lentement, et ça dure.", .striped),
            (50, "Gros moteur", "50 footings faciles. L'endurance est là.", .double),
            (75, "Pas de croisière", "75 footings faciles. Tes jambes connaissent le chemin.", .double),
            (100, "Cent faciles", "100 footings faciles. La patience paie.", .notched),
            (150, "Grande réserve", "150 footings faciles. Tu as de la marge.", .notched),
            (250, "Inépuisable", "250 footings faciles. Une base en béton.", .night)
        ]),
        BadgeFamily(.longue, "Plus longue course", .run, "mountain.2.fill", "km", "km", [
            (3, "Première sortie", "3 km d'une traite. C'est un début.", .mat),
            (5, "Cinq d'un coup", "5 km sans t'arrêter là.", .striped),
            (8, "Plus loin", "8 km. Tu repousses la ligne.", .striped),
            (10, "Dix d'un trait", "10 km. Un vrai cap.", .double),
            (12, "Hors du quartier", "12 km. Tu découvres du pays.", .notched),
            (15, "Longue route", "15 km. Tu gères ton effort.", .notched),
            (18, "Presque semi", "18 km. Le semi n'est plus loin.", .night),
            (21, "Taille semi", "21 km. Énorme.", .night),
            (42, "Taille marathon", "42 km. Il n'y a rien à ajouter.", .shine)
        ]),
        BadgeFamily(.test, "Tests de 3 km", .run, "stopwatch.fill", "test", "tests", [
            (1, "Chrono lancé", "Tu as ton repère. On construit dessus.", .mat),
            (3, "Prise de mesure", "Trois tests. On voit le chemin.", .striped),
            (6, "Rendez-vous", "Six tests. Un bon rendez-vous avec toi-même.", .double),
            (12, "Œil sur la montre", "Douze tests. Tu te connais par cœur.", .notched)
        ]),
        BadgeFamily(.gain, "Gain sur 3 km", .run, "bolt.fill", "seconde gagnée", "secondes gagnées", [
            (5, "Un souffle", "5 secondes de mieux. Ça bouge.", .striped),
            (15, "Accélération", "15 secondes de mieux qu'au départ.", .double),
            (30, "Demi-minute", "30 secondes gagnées. Joli.", .notched),
            (60, "Une minute", "Une minute de mieux. Tu te rends compte ?", .notched),
            (90, "Autre vitesse", "90 secondes gagnées. C'est un autre rythme.", .night),
            (120, "Fusée", "Deux minutes de mieux. Rien à dire.", .shine)
        ]),
        BadgeFamily(.course, "Courses officielles", .run, "flag.checkered", "course", "courses", [
            (1, "Jour J", "Tu l'as fait. Savoure.", .double),
            (2, "On remet ça", "Deux lignes d'arrivée. Tu y prends goût.", .notched),
            (3, "Tiercé", "Trois courses. Une belle série.", .notched),
            (5, "Cinq dossards", "Cinq dossards. Il va falloir un cadre.", .night),
            (10, "Pilier de course", "Dix courses. On te reconnaît au départ.", .night),
            (20, "Légende locale", "Vingt courses. Respect.", .shine)
        ]),
        BadgeFamily(.escalier, "Escaliers", .run, "figure.stairs", "séance d'escaliers", "séances d'escaliers", [
            (1, "Première marche", "La première marche est montée.", .mat),
            (3, "Pas d'ascenseur", "Trois séances. L'ascenseur attendra.", .striped),
            (5, "Ça grimpe", "Cinq fois en haut.", .striped),
            (10, "Dernier étage", "Dix séances. La vue est belle.", .double),
            (20, "Cage d'escalier", "Vingt séances. Tu connais chaque marche.", .notched),
            (35, "Gratte-ciel", "35 séances. Tu vois loin.", .notched),
            (50, "Au-dessus des toits", "50 séances. Tout le monde est en bas.", .night)
        ]),
        BadgeFamily(.renfo, "Séances de renfo", .strength, "dumbbell.fill", "renfo", "renfos", [
            (1, "Première charge", "Premier renfo. Ton corps dit merci.", .mat),
            (5, "À bloc", "Cinq renfos. Ça se met en place.", .striped),
            (10, "Solide", "Dix renfos. Ton corps encaisse mieux.", .striped),
            (25, "Charpente", "25 renfos. Ça tient debout.", .double),
            (50, "Béton armé", "50 renfos. Rien ne bouge.", .notched),
            (100, "Forteresse", "100 renfos. Bien bâti.", .night),
            (150, "Granit", "150 renfos. Taillé dans la roche.", .night),
            (250, "Monument", "250 renfos. On devrait te visiter.", .shine)
        ]),
        BadgeFamily(.pompe, "Pompes", .strength, "fig.pompe", "pompe", "pompes", [
            (50, "Premières pompes", "50 pompes. Les bras se réveillent.", .mat),
            (100, "Cent pompes", "100 pompes, série après série.", .striped),
            (250, "Bras chauds", "250 pompes. Ça rentre.", .striped),
            (500, "Bras d'acier", "500 pompes. Une par une.", .double),
            (1000, "Mille pompes", "1 000 pompes. Le sol te connaît.", .notched),
            (2000, "Piston", "2 000 pompes. Ça monte, ça descend.", .notched),
            (3000, "Haute pression", "3 000 pompes. Belle machine.", .night),
            (5000, "Pousse la Terre", "5 000 pompes. À ce stade, c'est elle qui descend.", .night),
            (10000, "Dix mille", "10 000 pompes. Un nombre qu'on répète deux fois.", .shine)
        ]),
        BadgeFamily(.trac, "Tractions", .strength, "fig.traction", "traction", "tractions", [
            (10, "Menton passé", "Dix tractions. Pas les plus faciles.", .striped),
            (25, "Bonne prise", "25 tractions. Tu t'accroches.", .double),
            (50, "Dos large", "50 tractions. Ça se voit de dos.", .double),
            (100, "Cent fois en haut", "100 tractions. La barre est à toi.", .notched),
            (250, "Poigne de fer", "250 tractions. Serre-moi la main doucement.", .night),
            (500, "Apesanteur", "500 tractions. On dirait que tu flottes.", .night),
            (1000, "Mille fois en haut", "1 000 tractions. Rare.", .shine)
        ]),
        BadgeFamily(.gainage, "Gainage", .strength, "fig.gainage", "minute", "minutes", [
            (5, "Planche posée", "Cinq minutes de planche, mises bout à bout.", .mat),
            (15, "Bien à plat", "Un quart d'heure de gainage.", .striped),
            (30, "Tronc solide", "30 minutes. Le centre tient.", .striped),
            (60, "Longue planche", "Une heure de planche. Pas d'un coup, heureusement.", .double),
            (120, "Dos droit", "Deux heures de gainage. Ça tient.", .notched),
            (300, "Statue", "Cinq heures sans bouger. Enfin presque.", .notched),
            (600, "Immobile", "Dix heures de gainage. Quel calme.", .night)
        ]),
        BadgeFamily(.defi, "Défis finis", .strength, "trophy.fill", "défi", "défis", [
            (1, "Défi relevé", "Ton premier défi, jusqu'au bout.", .striped),
            (3, "Goût du défi", "Trois défis. Tu en redemandes.", .double),
            (5, "Main levée", "Cinq défis. Toujours partant.", .double),
            (10, "Tête dure", "Dix défis finis. Bien vu.", .notched),
            (20, "Même pas peur", "Vingt défis. Ils peuvent venir.", .night),
            (50, "Chasse aux défis", "50 défis. Il va falloir en inventer.", .night),
            (100, "Centurie", "100 défis. Impressionnant.", .shine)
        ]),
        BadgeFamily(.round, "Rounds", .strength, "figure.kickboxing", "round", "rounds", [
            (5, "Cinq rounds", "Cinq rounds. Toujours debout.", .mat),
            (15, "Bonne garde", "15 rounds. Les mains restent hautes.", .striped),
            (30, "Jeu de jambes", "30 rounds. Ça danse.", .double),
            (60, "Dans le ring", "60 rounds. Tu es chez toi.", .notched),
            (100, "Cent rounds", "100 rounds. La cloche te connaît.", .notched),
            (250, "Coup de tonnerre", "250 rounds. Ça compte.", .night),
            (500, "Ceinture", "500 rounds. Elle est méritée.", .shine)
        ]),
        BadgeFamily(.serie, "Série active", .rhythm, "flame.fill", "semaine", "semaines", [
            (2, "Bien lancé", "Deux semaines. Le rythme est pris.", .mat),
            (4, "En rythme", "Un mois actif. C'est là que ça commence à se voir.", .mat),
            (8, "Métronome", "Huit semaines. Réglé comme une horloge.", .striped),
            (12, "Belle saison", "Douze semaines. Une saison entière.", .striped),
            (16, "Régularité", "16 semaines. C'est devenu normal.", .double),
            (20, "Feu continu", "20 semaines. La flamme tient.", .double),
            (26, "Une demi-année", "26 semaines. La moitié d'une année.", .notched),
            (39, "Neuf mois", "39 semaines. Une belle aventure.", .notched),
            (52, "Année de feu", "52 semaines. Une année entière.", .night),
            (104, "Flamme éternelle", "Deux ans. Chapeau.", .night)
        ]),
        BadgeFamily(.active, "Semaines actives", .rhythm, "calendar", "semaine active", "semaines actives", [
            (1, "Ça bouge", "Une première semaine active.", .mat),
            (10, "Dix semaines", "Dix semaines où tu as bougé.", .striped),
            (25, "Bonne habitude", "25 semaines actives.", .striped),
            (50, "Mode de vie", "50 semaines actives. Ça fait partie de toi.", .double),
            (100, "Cent semaines", "100 semaines actives.", .notched),
            (150, "Vieille amitié", "150 semaines avec le sport.", .notched),
            (250, "Toute une vie", "250 semaines actives. Presque cinq ans.", .night)
        ]),
        BadgeFamily(.parfaite, "Semaines parfaites", .rhythm, "star.fill", "semaine parfaite", "semaines parfaites", [
            (1, "Semaine parfaite", "Tout y est. Belle semaine.", .double),
            (3, "Trois étoiles", "Trois semaines parfaites.", .double),
            (5, "Main pleine", "Cinq semaines parfaites.", .notched),
            (10, "Dix sur dix", "Dix semaines parfaites.", .notched),
            (15, "Constellation", "15 semaines parfaites. Ça brille.", .night),
            (20, "Ciel étoilé", "20 semaines parfaites.", .night),
            (30, "Voie lactée", "30 semaines parfaites. À perte de vue.", .shine),
            (50, "Supernova", "50 semaines parfaites. Hors norme.", .shine)
        ]),
        BadgeFamily(.seance, "Séances du plan", .rhythm, "checkmark.circle.fill", "séance", "séances", [
            (1, "Premier pas", "C'est parti. Le plus dur est fait.", .mat),
            (5, "Main tendue", "Cinq séances. On fait équipe.", .striped),
            (10, "Cap des 10", "Dix séances. Ça s'installe.", .striped),
            (25, "Cap des 25", "25 séances. C'est du solide.", .double),
            (50, "Cinquantaine", "50 séances. Tu as trouvé ta place.", .double),
            (100, "Centaine", "100 séances. Un sacré chemin.", .notched),
            (150, "Bien rodé", "150 séances. Tout roule.", .notched),
            (250, "Vieille branche", "250 séances. Tu connais la musique.", .night),
            (500, "Cinq cents fois", "500 séances. Cinq cents fois tu y es allé.", .night),
            (750, "Grande maison", "750 séances. Tu fais partie des murs.", .shine),
            (1000, "Millénaire", "1 000 séances. Je n'ai plus de mots.", .shine)
        ]),
        BadgeFamily(.heure, "Heures de sport", .rhythm, "clock.fill", "heure", "heures", [
            (1, "Première heure", "Une heure de sport. La première d'une longue liste.", .mat),
            (5, "Demi-journée", "Cinq heures de sport.", .striped),
            (10, "Dix heures", "Dix heures de sport. Bien employées.", .striped),
            (24, "Tour du cadran", "24 heures de sport. Un jour entier.", .double),
            (50, "Deux jours pleins", "50 heures. Deux jours et deux nuits.", .notched),
            (100, "Cent heures", "100 heures de sport.", .notched),
            (200, "Hors du temps", "200 heures. Tu ne regardes plus la montre.", .night),
            (500, "Jour et nuit", "500 heures. Trois semaines, jour et nuit.", .night),
            (1000, "Mille heures", "1 000 heures. C'est immense.", .shine)
        ]),
        BadgeFamily(.plan, "Plans terminés", .rhythm, "map.fill", "plan", "plans", [
            (1, "Jusqu'au bout", "Plan terminé. Tu peux être fier de toi.", .double),
            (2, "Deuxième tour", "Deux plans terminés. On repart quand tu veux.", .notched),
            (3, "Trilogie", "Trois plans terminés. Une vraie histoire.", .notched),
            (5, "Grand voyage", "Cinq plans terminés. Que de chemin.", .night),
            (7, "Sept vies", "Sept plans terminés.", .night),
            (10, "Grand maître", "Dix plans terminés. Tu pourrais prendre ma place.", .shine)
        ]),
        BadgeFamily(.moment, "Grands moments", .rhythm, "flag.fill", "fois", "fois", [
            (25, "Bien parti", "Un quart du plan. Le décor est planté.", .striped),
            (50, "Mi-parcours", "La moitié est derrière toi.", .double),
            (75, "Dernier quart", "Trois quarts de fait. On voit la fin.", .notched)
        ]),
        BadgeFamily(.retour, "Retours au coach", .rhythm, "bubble.left.fill", "retour", "retours", [
            (1, "Premier mot", "Merci. Ça m'aide à t'aider.", .mat),
            (10, "On se parle", "Dix retours. Je te connais mieux.", .striped),
            (30, "Bonne entente", "30 retours. On se comprend.", .striped),
            (50, "Franc-parler", "50 retours. Continue de me dire.", .double),
            (100, "Grande causerie", "100 retours. Ton plan te ressemble.", .double),
            (250, "Livre ouvert", "250 retours. Je n'ai plus de secret pour toi non plus.", .notched)
        ]),
        BadgeFamily(.repos, "Vrais repos", .rest, "moon.zzz.fill", "semaine", "semaines", [
            (1, "Pieds en l'air", "Un vrai jour de repos. Bien joué.", .mat),
            (4, "Vrai repos", "Le repos fait partie du plan. Tu l'as compris.", .striped),
            (8, "Batterie pleine", "Huit semaines avec un vrai repos.", .double),
            (12, "Art de la sieste", "Douze semaines avec un vrai repos.", .notched),
            (26, "Sommeil profond", "26 semaines avec un vrai repos.", .notched),
            (52, "Grand sage", "Une année à savoir te reposer.", .night),
            (104, "Zen", "Deux ans d'équilibre. Tout est là.", .shine)
        ]),
        BadgeFamily(.leger, "Semaines allégées", .rest, "leaf.fill", "semaine allégée", "semaines allégées", [
            (1, "Lever le pied", "Tu as su ralentir. C'est comme ça qu'on progresse.", .striped),
            (2, "Pas pressé", "Deux semaines allégées, bien suivies.", .double),
            (4, "Plume", "Quatre semaines légères. Tu reviens plus fort.", .notched),
            (8, "Jardin secret", "Huit semaines allégées. Ça pousse.", .notched),
            (12, "Forêt", "Douze semaines allégées. La patience a grandi.", .night)
        ]),
        BadgeFamily(.calme, "Séances calmes", .rest, "figure.mind.and.body", "séance calme", "séances calmes", [
            (1, "Grande respiration", "Première séance calme. Respire.", .mat),
            (5, "Délié", "Cinq séances calmes. Ça s'assouplit.", .striped),
            (10, "Roseau", "Dix séances calmes. Ça plie, ça tient.", .double),
            (25, "Eau calme", "25 séances calmes.", .double),
            (50, "Chat", "50 séances calmes. Tu retombes toujours sur tes pieds.", .notched)
        ]),
        BadgeFamily(.sports, "Sports différents", .rest, "square.stack.fill", "sport", "sports", [
            (2, "Double jeu", "Deux sports. Ils s'entraident.", .mat),
            (3, "Touche-à-tout", "Trois sports différents.", .striped),
            (5, "Couteau suisse", "Cinq sports. Toujours un pour servir.", .double),
            (7, "Curiosité", "Sept sports. Et le prochain ?", .double),
            (10, "Décathlon", "Dix sports différents. Dix.", .notched)
        ]),
        BadgeFamily(.mini, "Mini-séances", .rest, "plus.circle.fill", "mini-séance", "mini-séances", [
            (1, "Petit plus", "Une mini-séance. Dix minutes bien placées.", .mat),
            (5, "Entre deux portes", "Cinq mini-séances.", .striped),
            (10, "Petits ruisseaux", "Dix mini-séances. Ça fait les grandes rivières.", .double),
            (25, "Salle de bain", "25 mini-séances. Le carrelage est témoin.", .double),
            (50, "Mine de rien", "50 mini-séances. Mine de rien, ça compte.", .notched)
        ])
    ]

    static let secrets: [Badge] = [
        Badge(id: "secret-avant-le-jour", name: "Avant le jour", phrase: "La ville dormait encore.", finish: .striped, symbol: "sunrise.fill"),
        Badge(id: "secret-oiseau-de-nuit", name: "Oiseau de nuit", phrase: "Les lampadaires t'ont vu passer.", finish: .striped, symbol: "moon.stars.fill"),
        Badge(id: "secret-jour-en-plus", name: "Jour en plus", phrase: "Un jour qui n'existe que tous les quatre ans.", finish: .shine, symbol: "calendar.badge.plus"),
        Badge(id: "secret-bonne-annee", name: "Bonne année", phrase: "Première séance de l'année. Bonne année.", finish: .double, symbol: "party.popper.fill"),
        Badge(id: "secret-bougie", name: "Bougie", phrase: "Un an de plus ensemble.", finish: .night, symbol: "birthday.cake.fill"),
        Badge(id: "secret-vendredi-13", name: "Vendredi 13", phrase: "Et tout s'est bien passé.", finish: .double, symbol: "exclamationmark.triangle.fill"),
        Badge(id: "secret-compte-rond", name: "Compte rond", phrase: "Pile. Tu l'as fait exprès ?", finish: .double, symbol: "target"),
        Badge(id: "secret-fine-oreille", name: "Fine oreille", phrase: "Tu as écouté ton corps. Bien joué.", finish: .notched, symbol: "ear.fill"),
        Badge(id: "secret-retour-gagnant", name: "Retour gagnant", phrase: "Content de te revoir.", finish: .notched, symbol: "arrow.uturn.left"),
        Badge(id: "secret-quatre-saisons", name: "Quatre saisons", phrase: "Printemps, été, automne, hiver.", finish: .night, symbol: "snowflake"),
        Badge(id: "secret-grand-air", name: "Grand air", phrase: "Ça sent bon la forêt.", finish: .striped, symbol: "tree.fill"),
        Badge(id: "secret-croissants", name: "Croissants", phrase: "Ils sont mérités.", finish: .double, symbol: "cup.and.saucer.fill"),
        Badge(id: "secret-plan-b", name: "Plan B", phrase: "Un autre moment, et c'est fait.", finish: .striped, symbol: "arrow.triangle.branch")
    ]

    static let all: [Badge] = families.flatMap(\.badges) + secrets
    static let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    private static let familyById = Dictionary(uniqueKeysWithValues: families.map { ($0.id, $0) })
    static func family(_ id: BadgeFamily.ID) -> BadgeFamily { familyById[id]! }
}
