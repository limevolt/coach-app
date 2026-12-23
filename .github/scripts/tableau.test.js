// Test à blanc de tableau.js avec un faux GitHub (#226). Lancer : node .github/scripts/tableau.test.js
process.env.PAUSE_MS = '0';
const assert = require('assert');
const ranger = require('./tableau.js');

const COLS = ['À analyser', 'À faire', 'À toi', 'En cours', 'À tester par moi', 'À fusionner', 'Fait', 'Annulé'];
const opts = COLS.map((name, i) => ({ id: 'o' + i, name }));
const id = (name) => opts.find((o) => o.name === name).id;

// Issue ouverte fictive : sa carte est dans `col`, déplacée à `moved` ; `reopened` = date de la dernière
// réouverture ou du dernier changement d'étiquette.
function issue(number, col, { labels = ['à retester'], moved = '2026-01-02T00:00:00Z', reopened } = {}) {
  return {
    __typename: 'Issue', id: 'I' + number, number, state: 'OPEN', stateReason: null,
    labels: { nodes: labels.map((name) => ({ name })) },
    timelineItems: { nodes: reopened ? [{ createdAt: reopened }] : [] },
    closedByPullRequestsReferences: { nodes: [] },
    projectItems: { nodes: [{ id: 'it' + number, isArchived: false, project: { id: 'P' },
      fieldValueByName: { optionId: id(col), updatedAt: moved }, prio: null }] },
  };
}

async function run(issues, { payload = {}, closeFails = false } = {}) {
  const calls = [];
  let failed = null;
  const github = {
    graphql: async (q, v) => {
      // La lecture des issues doit demander les réouvertures et les changements d'étiquette (#226).
      if (q.includes('issues(first: 50')) {
        for (const t of ['REOPENED_EVENT', 'LABELED_EVENT', 'UNLABELED_EVENT', 'UnlabeledEvent { createdAt }']) assert(q.includes(t), t);
      }
      if (q.includes('repositoryOwner')) return { repositoryOwner: { projectsV2: { nodes: [{ id: 'P', title: 'Coach App' }] } } };
      if (q.includes('field(name: "Status")')) return { node: { field: { id: 'F', options: opts } } };
      if (q.includes('fields(first: 50)')) return { node: { fields: { nodes: [{ name: 'Priorité', id: 'PF',
        options: [{ id: 'h', name: 'Haute' }, { id: 'n', name: 'Normale' }, { id: 'b', name: 'Basse' }] }] } } };
      if (q.includes('issues(first: 50') && q.includes('states: OPEN')) return { repository: { issues: { pageInfo: { hasNextPage: false }, nodes: issues } } };
      if (q.includes('issues(first: 50')) return { repository: { issues: { pageInfo: { hasNextPage: false }, nodes: [] } } };
      if (q.includes('pullRequests(first: 50')) return { repository: { pullRequests: { pageInfo: { hasNextPage: false }, nodes: [] } } };
      if (q.includes('updateProjectV2ItemFieldValue') && v.f === 'F') calls.push(['move', v.i, v.o]);
      if (q.includes('items(first: 100')) return { node: { items: { pageInfo: { hasNextPage: false }, nodes: [] } } };
      return {};
    },
  };
  // Les issues passent par un autre jeton que le tableau : `github` n'a pas `rest` ici, exprès.
  const issuesApi = {
    rest: { issues: {
      update: async (a) => { if (closeFails) throw new Error('403'); calls.push(['close', a.issue_number, a.state_reason]); },
      removeLabel: async (a) => calls.push(['unlabel', a.issue_number, a.name]),
      createComment: async (a) => calls.push(['comment', a.issue_number]),
    } },
  };
  const core = { info() {}, warning() {}, setFailed: (m) => { failed = m; } };
  await ranger({ github, issuesApi, core, context: { repo: { owner: 'o', repo: 'r' }, payload } });
  return { calls, failed };
}
const has = (calls, ...c) => calls.some((x) => c.every((v, i) => x[i] === v));

(async () => {
  // Carte mise à la main dans Fait : fermée, étiquette retirée, commentaire, carte laissée dans Fait.
  let r = await run([issue(1, 'Fait'), issue(2, 'À tester par moi')]);
  assert(has(r.calls, 'close', 1, 'completed') && has(r.calls, 'unlabel', 1) && has(r.calls, 'comment', 1));
  assert(!has(r.calls, 'move', 'it1') && !has(r.calls, 'close', 2) && !has(r.calls, 'move', 'it2'));

  // Carte mise à la main dans Annulé : fermée comme non prévue.
  r = await run([issue(3, 'Annulé')]);
  assert(has(r.calls, 'close', 3, 'not_planned'));

  // Issue `obsolète` dans Annulé (placée par le script) : jamais fermée.
  r = await run([issue(4, 'Annulé', { labels: ['obsolète'] })]);
  assert(!has(r.calls, 'close', 4));

  // Issue rouverte après le dernier déplacement de sa carte : pas fermée, remise dans sa colonne.
  r = await run([issue(5, 'Fait', { moved: '2026-01-01T00:00:00Z', reopened: '2026-01-03T00:00:00Z' })]);
  assert(!has(r.calls, 'close', 5) && has(r.calls, 'move', 'it5', id('À tester par moi')));

  // Rouverte, puis carte remise dans Fait par le propriétaire : fermée.
  r = await run([issue(6, 'Fait', { moved: '2026-01-04T00:00:00Z', reopened: '2026-01-03T00:00:00Z' })]);
  assert(has(r.calls, 'close', 6, 'completed'));

  // `obsolète` retiré après que le script a mis la carte dans Annulé : pas fermée, remise dans sa colonne.
  r = await run([issue(9, 'Annulé', { moved: '2026-01-01T00:00:00Z', reopened: '2026-01-02T00:00:00Z' })]);
  assert(!has(r.calls, 'close', 9) && has(r.calls, 'move', 'it9', id('À tester par moi')));

  // Issue `obsolète` mise à la main dans Fait : fermée comme terminée, `obsolète` retiré.
  r = await run([issue(10, 'Fait', { labels: ['obsolète'] })]);
  assert(has(r.calls, 'close', 10, 'completed') && has(r.calls, 'unlabel', 10, 'obsolète'));

  // Événement « reopened » de cette issue : pas fermée.
  r = await run([issue(7, 'Fait')], { payload: { action: 'reopened', issue: { number: 7 } } });
  assert(!has(r.calls, 'close', 7));

  // Fermeture refusée : carte laissée dans Fait, pas de commentaire, passage en échec.
  r = await run([issue(8, 'Fait')], { closeFails: true });
  assert(!has(r.calls, 'move', 'it8') && !has(r.calls, 'comment', 8) && r.failed);

  console.log('tableau.test.js : OK');
})().catch((e) => { console.error(e); process.exit(1); });
