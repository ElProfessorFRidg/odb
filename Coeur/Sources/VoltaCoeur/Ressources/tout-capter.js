// Tout capter, moment par moment. Entre deux moments, une seule chose change dans la voiture.
const moments = [
  ['depart', 'Prête, à l’arrêt. Compte 12 minutes.'],
  ['frein', 'Appuie sur le frein'],
  ['frein-fort', 'Appuie fort sur le frein'],
  ['arriere', 'Frein appuyé, passe en R'],
  ['parking', 'Remets en P, sans frein'],
  ['volant', 'Tourne le volant à gauche'],
  ['feux', 'Allume les feux'],
  ['chauffage', 'Mets le chauffage à fond'],
];
for (const [cle, consigne] of moments) {
  if (!(await demander(consigne))) continue;
  afficher('Écoute');
  // La première fois, toute la prise. Ensuite, seulement là où quelque chose circule. Certaines trames ne passent qu'une fois par seconde.
  const trames = await reecouter(1.2);
  noter(cle + ' trames', trames);
  const lus = {};
  for (const [i, c] of codes.entries()) {
    if (i % 10 === 0) { afficher('Codes'); avancer(i / codes.length); }
    const r = await lire(c.id);
    if (r) lus[c.id] = r.brut;
  }
  noter(cle + ' codes', lus);
  afficher(Object.keys(trames).length + ' trames, ' + Object.keys(lus).length + ' codes');
}
