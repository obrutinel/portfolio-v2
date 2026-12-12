import { defineConfig } from 'astro/config';

// https://astro.build/config
export default defineConfig({
	site: 'https://www.web-worker.fr',
	build: {
		// Le CSS du site est très léger : on l'injecte dans la page pour supprimer
		// les requêtes qui bloquent le rendu.
		inlineStylesheets: 'always',
	},
});
