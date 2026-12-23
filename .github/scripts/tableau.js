// Range les cartes du tableau GitHub « Coach App » d'après l'état et les étiquettes
// des issues et pull requests. Lancé par .github/workflows/tableau.yml.
//
// Règles (la première qui s'applique gagne) :
//   pull request ouverte          → À fusionner (brouillon → En cours)
//   pull request fermée/fusionnée → Fait
//   issue ouverte mise à la main dans Fait / Annulé → fermée (terminée / non prévue), carte laissée là (#226)
//   `obsolète`, ou issue fermée « non prévue » ou en double → Annulé
//   issue fermée                  → Fait
//   `attend ta réponse`           → À toi (une question attend le propriétaire)
//   `à retester`                  → À tester par moi
//   `en cours` ou PR ouverte liée → En cours
//   `à analyser`                  → À analyser (idée à creuser avant de la faire)
//   sinon                         → À faire
//
// Toute issue ouverte a sa carte : une carte archivée est désarchivée (sinon elle disparaît des colonnes).
//
// Priorité : le champ « Priorité » du tableau (créé s'il manque, option ajoutée s'il en manque une) suit les
//   étiquettes `priorité bloquante` → Bloquante, `priorité haute` → Haute, `priorité basse` → Basse, sinon → Normale.
// Dans chaque colonne, les cartes sont rangées Bloquante, Haute, Normale, puis Basse, et à priorité égale
// de la plus ancienne à la plus récente. Les vues du tableau doivent rester sans tri (« No sorting »),
// sinon GitHub ignore cet ordre.

const TITRE = 'Coach App';
const COL = {
  analyse: 'À analyser',
  todo: 'À faire',
  answer: 'À toi',
  doing: 'En cours',
  test: 'À tester par moi',
  merge: 'À fusionner',
  done: 'Fait',
  cancel: 'Annulé',
};

const PRIO = { bloquante: 'Bloquante', haute: 'Haute', normale: 'Normale', basse: 'Basse' };
const PRIO_RANG = { bloquante: 0, haute: 1, normale: 2, basse: 3 };
const PRIO_COULEUR = { bloquante: 'RED', haute: 'ORANGE', normale: 'GRAY', basse: 'BLUE' };

const STATUT = `projectItems(first: 10, includeArchived: true) { nodes { id isArchived project { id }
  fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { optionId updatedAt } }
  prio: fieldValueByName(name: "Priorité") { ... on ProjectV2ItemFieldSingleSelectValue { optionId } } } }`;
// Champs lus pour une issue et pour une pull request. Une liste d'issues ne peut
// contenir que des issues : on n'y demande que les champs d'issue (et inversement).
// L'état d'une PR est lu sous le nom prState : GitHub refuse deux champs « state »
// de types différents dans la même requête (issue ou PR).
const ISSUE = `__typename id number state stateReason labels(first: 20) { nodes { name } }
  timelineItems(itemTypes: [REOPENED_EVENT, LABELED_EVENT, UNLABELED_EVENT], last: 1) { nodes {
    ... on ReopenedEvent { createdAt } ... on LabeledEvent { createdAt } ... on UnlabeledEvent { createdAt } } }
  closedByPullRequestsReferences(first: 5, includeClosedPrs: false) { nodes { state } }
  ${STATUT}`;
const PR = `__typename id number prState: state isDraft labels(first: 20) { nodes { name } }
  closingIssuesReferences(first: 10) { nodes { number } }
  ${STATUT}`;
const CHAMPS = { issues: ISSUE, pullRequests: PR };
const LES_DEUX = `... on Issue { ${ISSUE} } ... on PullRequest { ${PR} }`;

function colonne(n) {
  const labels = n.labels.nodes.map((l) => l.name.toLowerCase());
  if (n.__typename === 'PullRequest') {
    if (n.prState !== 'OPEN') return 'done';
    return n.isDraft ? 'doing' : 'merge';
  }
  if (labels.includes('obsolète')) return 'cancel';
  if (n.state === 'CLOSED') return n.stateReason === 'NOT_PLANNED' || n.stateReason === 'DUPLICATE' ? 'cancel' : 'done';
  if (labels.includes('attend ta réponse')) return 'answer';
  if (labels.includes('à retester')) return 'test';
  if (labels.includes('en cours')) return 'doing';
  if (n.closedByPullRequestsReferences.nodes.some((p) => p.state === 'OPEN')) return 'doing';
  if (labels.includes('à analyser')) return 'analyse';
  return 'todo';
}

function priorite(n) {
  const labels = n.labels.nodes.map((l) => l.name.toLowerCase());
  if (labels.includes('priorité bloquante')) return 'bloquante';
  if (labels.includes('priorité haute')) return 'haute';
  if (labels.includes('priorité basse')) return 'basse';
  return 'normale';
}

// Pause après chaque fermeture : GitHub limite les écritures trop rapprochées.
const pause = () => new Promise((r) => setTimeout(r, Number(process.env.PAUSE_MS ?? 1000)));

// `github` (PROJECT_TOKEN) lit et range le tableau. `issuesApi` (jeton automatique du dépôt, droit
// « issues: write » de tableau.yml) ferme et commente les issues : PROJECT_TOKEN garde la seule case « project »,
// et ces fermetures ne relancent pas l'action.
module.exports = async ({ github, issuesApi = github, context, core }) => {
  const { owner, repo } = context.repo;

  // 1. Le tableau et sa colonne « Status »
  const q = await github.graphql(
    `query($login: String!) { repositoryOwner(login: $login) {
      ... on User { projectsV2(first: 50) { nodes { id title } } }
      ... on Organization { projectsV2(first: 50) { nodes { id title } } } } }`,
    { login: owner }
  );
  const proj = q.repositoryOwner.projectsV2.nodes.find((p) => p.title === TITRE);
  if (!proj) return core.setFailed(`Tableau « ${TITRE} » introuvable (vérifier le secret PROJECT_TOKEN).`);

  const f = await github.graphql(
    `query($id: ID!) { node(id: $id) { ... on ProjectV2 {
      field(name: "Status") { ... on ProjectV2SingleSelectField { id options { id name } } } } } }`,
    { id: proj.id }
  );
  const status = f.node.field;
  const opt = {};
  for (const [k, nom] of Object.entries(COL)) {
    const o = status.options.find((x) => x.name === nom);
    // « À toi » et « À analyser » sont récentes : tant qu'elles n'existent pas, leurs cartes restent dans « À faire ».
    if (!o && (k === 'answer' || k === 'analyse' || k === 'cancel')) { core.warning(`Colonne « ${nom} » absente : ajoute-la au tableau.`); continue; }
    if (!o) return core.setFailed(`Colonne « ${nom} » introuvable sur le tableau.`);
    opt[k] = o.id;
  }
  if (!opt.answer) opt.answer = opt.todo;
  if (!opt.analyse) opt.analyse = opt.todo;
  if (!opt.cancel) opt.cancel = opt.done;

  // Champ « Priorité » : créé au premier passage s'il n'existe pas.
  const CHAMP_PRIO = `... on ProjectV2SingleSelectField { id options { id name } }`;
  // (lire tous les champs : demander un champ absent par son nom fait échouer la requête)
  const fp = await github.graphql(
    `query($id: ID!) { node(id: $id) { ... on ProjectV2 { fields(first: 50) { nodes {
      ... on ProjectV2FieldCommon { name } ${CHAMP_PRIO} } } } } }`,
    { id: proj.id }
  );
  let prioChamp = fp.node.fields.nodes.find((x) => x.name === 'Priorité' && x.options);
  if (!prioChamp) {
    const r = await github.graphql(
      `mutation($p: ID!, $o: [ProjectV2SingleSelectFieldOptionInput!]) { createProjectV2Field(input: {
        projectId: $p, dataType: SINGLE_SELECT, name: "Priorité", singleSelectOptions: $o }) {
        projectV2Field { ${CHAMP_PRIO} } } }`,
      { p: proj.id, o: Object.entries(PRIO).map(([k, name]) => ({ name, color: PRIO_COULEUR[k], description: '' })) }
    );
    prioChamp = r.createProjectV2Field.projectV2Field;
    core.info('Champ « Priorité » créé sur le tableau.');
  }
  // Option manquante (ex. « Bloquante » ajoutée après coup) : on remet la liste complète des options.
  // Les valeurs des cartes sont réécrites juste après, d'après les étiquettes.
  if (Object.values(PRIO).some((nom) => !prioChamp.options.some((x) => x.name === nom))) {
    const r = await github.graphql(
      `mutation($f: ID!, $o: [ProjectV2SingleSelectFieldOptionInput!]) { updateProjectV2Field(input: {
        fieldId: $f, singleSelectOptions: $o }) { projectV2Field { ${CHAMP_PRIO} } } }`,
      { f: prioChamp.id, o: Object.entries(PRIO).map(([k, name]) => ({ name, color: PRIO_COULEUR[k], description: '' })) }
    );
    prioChamp = r.updateProjectV2Field.projectV2Field;
    core.info('Options du champ « Priorité » mises à jour.');
  }
  const prioOpt = {};
  for (const [k, nom] of Object.entries(PRIO)) {
    const o = prioChamp.options.find((x) => x.name === nom);
    if (o) prioOpt[k] = o.id;
    else core.warning(`Option « ${nom} » absente du champ Priorité.`);
  }

  // 2. Placer une issue ou une PR dans la bonne colonne
  // Carte d'une issue ouverte mise à la main dans « Fait » ou « Annulé » (#226) : c'est la décision du
  // propriétaire. On ferme l'issue (terminée ou non prévue) au lieu de remettre la carte en arrière.
  // Pas de fermeture quand la carte est déjà là où ses étiquettes la placent (issue `obsolète` dans Annulé :
  // c'est le script qui l'y a mise, et le propriétaire ferme lui-même), ni quand la carte n'a pas bougé
  // depuis la dernière réouverture ou le dernier changement d'étiquette de l'issue : l'écart vient alors de
  // l'issue (rouverte, `obsolète` retiré…), pas d'un déplacement du propriétaire.
  let echecs = 0;
  async function fermerSiRangeeALaMain(n, item, col) {
    if (n.__typename !== 'Issue' || n.state !== 'OPEN' || !item?.fieldValueByName) return false;
    const actuelle = item.fieldValueByName.optionId;
    if (actuelle === opt[col]) return false;
    const fait = actuelle === opt.done;
    const annule = !fait && actuelle === opt.cancel;
    if (!fait && !annule) return false;
    if (context.payload.action === 'reopened' && context.payload.issue?.number === n.number) return false;
    const changee = n.timelineItems?.nodes?.[0]?.createdAt;
    const deplacee = item.fieldValueByName.updatedAt;
    if (changee && (!deplacee || new Date(deplacee) <= new Date(changee))) return false;
    const colonneNom = fait ? COL.done : COL.cancel;
    try {
      await issuesApi.rest.issues.update({
        owner, repo, issue_number: n.number, state: 'closed', state_reason: fait ? 'completed' : 'not_planned',
      });
    } catch (e) {
      // On laisse la carte où le propriétaire l'a mise ; le passage finit en échec pour que ça se voie.
      echecs++;
      core.warning(`#${n.number} : carte dans ${colonneNom}, mais fermeture impossible (${e.message}).`);
      return true;
    }
    // Étiquettes qui renverraient la carte ailleurs : `à retester`, et `obsolète` quand la carte est dans Fait.
    const aRetirer = n.labels.nodes.filter((l) => {
      const nom = l.name.toLowerCase();
      return nom === 'à retester' || (fait && nom === 'obsolète');
    });
    for (const l of aRetirer) {
      try { await issuesApi.rest.issues.removeLabel({ owner, repo, issue_number: n.number, name: l.name }); }
      catch (e) { if (e.status !== 404) core.warning(`#${n.number} : étiquette « ${l.name} » non retirée (${e.message}).`); }
    }
    try {
      await issuesApi.rest.issues.createComment({
        owner, repo, issue_number: n.number,
        body: fait
          ? 'Carte mise dans « Fait » sur le tableau : issue fermée (#226).'
          : 'Carte mise dans « Annulé » sur le tableau : issue fermée comme non prévue (#226).',
      });
    } catch (e) { core.warning(`#${n.number} : commentaire non posté (${e.message}).`); }
    core.info(`#${n.number} fermée (carte mise dans ${colonneNom})`);
    await pause();
    return true;
  }

  async function ranger(n) {
    const col = colonne(n);
    let item = n.projectItems.nodes.find((i) => i.project.id === proj.id);
    if (await fermerSiRangeeALaMain(n, item, col)) {
      // Issue fermée (ou à fermer au prochain passage) et carte laissée à sa place : seule la priorité compte.
      return { id: item.id, rang: PRIO_RANG[priorite(n)], numero: n.number, pr: false };
    }
    if (!item) {
      const r = await github.graphql(
        `mutation($p: ID!, $c: ID!) { addProjectV2ItemById(input: { projectId: $p, contentId: $c }) { item { id } } }`,
        { p: proj.id, c: n.id }
      );
      item = { id: r.addProjectV2ItemById.item.id, fieldValueByName: null };
    }
    // Une issue ou PR ouverte archivée n'apparaît dans aucune colonne : on la ressort.
    const ouverte = n.__typename === 'PullRequest' ? n.prState === 'OPEN' : n.state === 'OPEN';
    if (item.isArchived && ouverte) {
      await github.graphql(
        `mutation($p: ID!, $i: ID!) { unarchiveProjectV2Item(input: { projectId: $p, itemId: $i }) { item { id } } }`,
        { p: proj.id, i: item.id }
      );
      core.info(`#${n.number} désarchivée`);
    }
    const prio = priorite(n);
    if (prioOpt[prio] && item.prio?.optionId !== prioOpt[prio]) {
      await github.graphql(
        `mutation($p: ID!, $i: ID!, $f: ID!, $o: String!) { updateProjectV2ItemFieldValue(input: {
          projectId: $p, itemId: $i, fieldId: $f, value: { singleSelectOptionId: $o } }) { projectV2Item { id } } }`,
        { p: proj.id, i: item.id, f: prioChamp.id, o: prioOpt[prio] }
      );
    }
    const place = { id: item.id, rang: PRIO_RANG[prio], numero: n.number, pr: n.__typename === 'PullRequest' };
    if (item.fieldValueByName && item.fieldValueByName.optionId === opt[col]) return place;
    await github.graphql(
      `mutation($p: ID!, $i: ID!, $f: ID!, $o: String!) { updateProjectV2ItemFieldValue(input: {
        projectId: $p, itemId: $i, fieldId: $f, value: { singleSelectOptionId: $o } }) { projectV2Item { id } } }`,
      { p: proj.id, i: item.id, f: status.id, o: opt[col] }
    );
    core.info(`#${n.number} → ${COL[col]}`);
    return place;
  }

  // 4. Ordre des cartes : Bloquante, Haute, Normale, Basse ; à priorité égale, issues avant PR, puis la plus ancienne.
  async function ordonner(places) {
    const voulu = [...places]
      .sort((a, b) => a.rang - b.rang || a.pr - b.pr || a.numero - b.numero)
      .map((p) => p.id);
    const garde = new Set(voulu);
    const actuel = [];
    let apres = null;
    do {
      const r = await github.graphql(
        `query($id: ID!, $a: String) { node(id: $id) { ... on ProjectV2 {
          items(first: 100, after: $a) { pageInfo { hasNextPage endCursor } nodes { id } } } } }`,
        { id: proj.id, a: apres }
      );
      const c = r.node.items;
      actuel.push(...c.nodes.map((x) => x.id).filter((id) => garde.has(id)));
      apres = c.pageInfo.hasNextPage ? c.pageInfo.endCursor : null;
    } while (apres);
    let deplacees = 0;
    for (let i = 0; i < voulu.length; i++) {
      if (actuel[i] === voulu[i]) continue;
      const input = { projectId: proj.id, itemId: voulu[i] };
      if (i > 0) input.afterId = voulu[i - 1];
      await github.graphql(
        `mutation($in: UpdateProjectV2ItemPositionInput!) { updateProjectV2ItemPosition(input: $in) { clientMutationId } }`,
        { in: input }
      );
      const j = actuel.indexOf(voulu[i]);
      if (j >= 0) actuel.splice(j, 1);
      actuel.splice(i, 0, voulu[i]);
      deplacees++;
    }
    core.info(`${deplacees} cartes remises dans l'ordre des priorités.`);
  }

  async function un(numero) {
    const r = await github.graphql(
      `query($o: String!, $r: String!, $n: Int!) { repository(owner: $o, name: $r) {
        issueOrPullRequest(number: $n) { ${LES_DEUX} } } }`,
      { o: owner, r: repo, n: numero }
    );
    return r.repository.issueOrPullRequest;
  }

  async function liste(champ, filtre, toutes) {
    const res = [];
    let apres = null;
    do {
      const r = await github.graphql(
        `query($o: String!, $r: String!, $a: String) { repository(owner: $o, name: $r) {
          ${champ}(first: 50, after: $a, ${filtre}) { pageInfo { hasNextPage endCursor } nodes { ${CHAMPS[champ]} } } } }`,
        { o: owner, r: repo, a: apres }
      );
      const c = r.repository[champ];
      res.push(...c.nodes);
      apres = toutes && c.pageInfo.hasNextPage ? c.pageInfo.endCursor : null;
    } while (apres);
    return res;
  }

  // 3. Tout le tableau à chaque fois. Quand plusieurs issues changent d'un coup, GitHub annule les rangements
  // en attente sauf le dernier : un rangement d'un seul élément laissait donc des cartes sans colonne.
  // Le rangement complet (environ une minute) rattrape tout. `UN_SEUL` garde l'ancien comportement.
  const numero = context.payload.issue?.number ?? context.payload.pull_request?.number;
  if (numero && process.env.UN_SEUL === '1') {
    const n = await un(numero);
    await ranger(n);
    // Pas de remise en ordre ici : seul le rangement complet connaît toutes les cartes.
    if (n.__typename === 'PullRequest') {
      for (const i of n.closingIssuesReferences.nodes) await ranger(await un(i.number));
    }
    return;
  }

  const recents = 'orderBy: { field: UPDATED_AT, direction: DESC }';
  const tout = [
    ...(await liste('issues', 'states: OPEN', true)),
    ...(await liste('pullRequests', 'states: OPEN', true)),
    ...(await liste('issues', `states: CLOSED, ${recents}`, false)),
    ...(await liste('pullRequests', `states: [CLOSED, MERGED], ${recents}`, false)),
  ];
  const places = [];
  for (const n of tout) places.push(await ranger(n));
  core.info(`${tout.length} éléments vérifiés.`);
  await ordonner(places.filter(Boolean));
  if (echecs) core.setFailed(`${echecs} issue(s) rangée(s) à la main dans Fait ou Annulé n'ont pas pu être fermées : vérifier la permission « issues: write » dans tableau.yml.`);
};
