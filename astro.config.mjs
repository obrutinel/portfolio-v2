import { defineConfig } from 'astro/config';

// https://astro.build/config
export default defineConfig({
	site: 'https://www.web-worker.fr',
	// Même priorité des styles de composants qu'avec Astro 2 (rendu identique).
	scopedStyleStrategy: 'where',
	// Garder les espaces du HTML : la compression collait des mots autour des liens.
	compressHTML: false,
	build: {
		// Le CSS du site est très léger : on l'injecte dans la page pour supprimer
		// les requêtes qui bloquent le rendu.
		inlineStylesheets: 'always',
	},
});
