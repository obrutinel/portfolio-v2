// Sitemap généré à chaque build (date de dernière modification = date du build).
// Ajouter ici toute nouvelle page à indexer.
const pages = ['/', '/experiences/', '/competences/', '/mentions-legales/'];

export function GET({ site }) {
	const lastmod = new Date().toISOString();
	const urls = pages
		.map((path) => `\t<url>\n\t\t<loc>${new URL(path, site).href}</loc>\n\t\t<lastmod>${lastmod}</lastmod>\n\t</url>`)
		.join('\n');
	return new Response(
		`<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`,
		{ headers: { 'Content-Type': 'application/xml; charset=utf-8' } },
	);
}
