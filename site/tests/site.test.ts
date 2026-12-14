import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { join, relative } from 'node:path';
import { test } from 'node:test';
import { IMAGE, SUMS, sums } from '../scripts/og.ts';
import { LOGDASH_SITE } from '../src/lib/logdash.ts';
import worker, { type Env } from '../worker/index.ts';

const SITE = 'https://bestboy.dev/tony';
const DOWNLOAD_URL = 'https://bestboy.dev/download/tony';
const root = join(import.meta.dirname, '..');
const build = join(root, 'build', 'tony');
const content = join(root, 'content');

const docPaths = readdirSync(content, { recursive: true, encoding: 'utf8' })
	.filter((file) => file.endsWith('.md'))
	.map((file) => `/docs/${relative(content, join(content, file)).replace(/\.md$/u, '')}`.replace(/\/index$/u, ''));
const htmlPaths = ['', ...docPaths];

function read(path: string): string {
	return readFileSync(join(build, path), 'utf8');
}

function htmlFile(path: string): string {
	return path === '' ? 'index.html' : `${path.slice(1)}.html`;
}

function all(html: string, pattern: RegExp): string[] {
	return [...html.matchAll(pattern)].map((match) => match[1] ?? '');
}

test('llms.txt links the markdown of every content page', () => {
	const llms = read('llms.txt');
	for (const path of docPaths) assert.ok(llms.includes(`(${SITE}${path}.md)`), path);
});

test('every content page is served as markdown next to its page', () => {
	for (const path of docPaths) assert.ok(read(`${path.slice(1)}.md`).length > 0, path);
});

test('llms-full.txt holds every content page', () => {
	const full = read('llms-full.txt');
	for (const path of docPaths) assert.ok(full.includes(`Source: ${SITE}${path}\n`), path);
});

test('every page has one canonical URL under bestboy.dev/tony, and its own title, description, and H1', () => {
	const titles = new Set<string>();
	const descriptions = new Set<string>();
	for (const path of htmlPaths) {
		const html = read(htmlFile(path));
		assert.deepEqual(all(html, /<link rel="canonical" href="([^"]+)"/gu), [`${SITE}${path}`], path);
		const [title] = all(html, /<title>([^<]+)<\/title>/gu);
		const [description] = all(html, /<meta name="description" content="([^"]+)"/gu);
		assert.ok(title && description, path);
		titles.add(title);
		descriptions.add(description);
		assert.equal(all(html, /<h1\b[^>]*>/gu).length, 1, path);
	}
	assert.equal(titles.size, htmlPaths.length, 'titles are unique');
	assert.equal(descriptions.size, htmlPaths.length, 'descriptions are unique');
});

test('the home page leads with talking to your AI agents, and free, private dictation for Mac', () => {
	const html = read('index.html');
	assert.match(html, /<title>Tony - talk to your AI agents\. Free, private dictation for Mac<\/title>/u);
	const h1 = /<h1[^>]*>([\s\S]*?)<\/h1>/u.exec(html)?.[1]?.replace(/<[^>]+>/gu, '').replace(/\s+/gu, ' ').trim();
	assert.equal(h1, 'Talk to your AI agents. Free, private dictation for Mac.');
});

test('the home page describes Tony as a free SoftwareApplication in JSON-LD', () => {
	const [json] = all(read('index.html'), /<script type="application\/ld\+json">([^<]+)<\/script>/gu);
	assert.ok(json);
	const app = JSON.parse(json) as Record<string, unknown>;
	assert.equal(app['@type'], 'SoftwareApplication');
	assert.equal(app.name, 'Tony');
	assert.deepEqual(app.offers, { '@type': 'Offer', price: '0', priceCurrency: 'USD' });
	assert.equal(app.operatingSystem, 'macOS 15 or later');
	assert.equal(app.processorRequirements, 'Apple silicon');
	assert.equal(app.downloadUrl, 'https://bestboy.dev/download/tony');
	assert.equal(app.license, 'https://www.gnu.org/licenses/agpl-3.0.html');
	for (const key of ['image', 'screenshot'] as const) {
		const url = String(app[key]);
		assert.ok(url.startsWith('https://bestboy.dev/tony/'), url);
		assert.ok(existsSync(join(build, url.slice(SITE.length + 1))), url);
	}
});

test('every image has a size and alt text, and only the hero loads eagerly', () => {
	for (const path of htmlPaths) {
		for (const image of all(read(htmlFile(path)), /(<img\b[^>]*>)/gu)) {
			assert.match(image, /\bwidth="\d+"/u, image);
			assert.match(image, /\bheight="\d+"/u, image);
			assert.match(image, /\balt="[^"]*"/u, image);
		}
	}
	const images = all(read('index.html'), /(<img\b[^>]*>)/gu);
	const main = /<main\b[\s\S]*<\/main>/u.exec(read('index.html'))?.[0] ?? '';
	const below = all(main, /(<img\b[^>]*>)/gu).filter((image) => !image.includes('fetchpriority="high"'));
	assert.ok(below.length > 0, 'the page has images below the fold');
	for (const image of below) assert.ok(image.includes('loading="lazy"'), image);
	// The bar's brand icons sit above the fold on every page, so they load eagerly too.
	const content = images.filter((image) => /\.webp"/u.test(image) && /alt="[^"]+"/u.test(image) && !image.includes('app-icon'));
	for (const image of content) {
		assert.ok(/fetchpriority="high"/u.test(image) || image.includes('loading="lazy"'), image);
	}
});

test('every page loads its fonts, styles, scripts, and images from bestboy.dev/tony, no other origin', () => {
	for (const path of htmlPaths) {
		const html = read(htmlFile(path));
		const loads = [
			...all(html, /<(?:script|img|source)\b[^>]*\bsrc="([^"]+)"/gu),
			...all(html, /<link\b[^>]*\brel="(?:stylesheet|preload|modulepreload|icon|apple-touch-icon)"[^>]*\bhref="([^"]+)"/gu),
			...all(html, /url\(["']?([^"')]+)/gu),
		];
		assert.ok(loads.some((url) => url.endsWith('.woff2')), `${path} preloads its font`);
		for (const url of loads) assert.match(url, /^(\/tony\/|data:)/u, `${path}: ${url}`);
	}
});

test('the languages page names all 25 languages', () => {
	const page = read('docs/languages.html');
	const languages = ['Bulgarian', 'Croatian', 'Czech', 'Danish', 'Dutch', 'English', 'Estonian', 'Finnish', 'French', 'German', 'Greek', 'Hungarian', 'Italian', 'Latvian', 'Lithuanian', 'Maltese', 'Polish', 'Portuguese', 'Romanian', 'Russian', 'Slovak', 'Slovenian', 'Spanish', 'Swedish', 'Ukrainian'];
	for (const language of languages) assert.ok(page.includes(`<td>${language}</td>`), language);
});

// Prerendering checks hash links, but files the home page as /tony/, so it skips links to /tony#id.
test('every link to a section of the home page lands on its id', () => {
	const ids = new Set(all(read('index.html'), /\bid="([^"]+)"/gu));
	for (const path of htmlPaths) {
		for (const id of all(read(htmlFile(path)), /href="\/tony#([^"]+)"/gu)) assert.ok(ids.has(id), `${path}: #${id}`);
	}
});

test('the sitemap lists every page by its canonical URL', () => {
	const locs = all(read('sitemap.xml'), /<loc>([^<]+)<\/loc>/gu);
	assert.deepEqual(locs.toSorted(), htmlPaths.map((path) => `${SITE}${path}`).toSorted());
});

test('the 404 page and the Open Graph card are not indexed', () => {
	for (const file of ['404.html', 'og.html']) assert.match(read(file), /<meta name="robots" content="noindex"/u, file);
});

const assets: Env = {
	ASSETS: {
		fetch: (request) =>
			Promise.resolve(
				new Response(new URL(request.url).pathname, {
					headers: { 'Set-Cookie': 'a=b', 'Content-Type': 'text/html' },
				}),
			),
	},
};

function get(url: string): Promise<Response> {
	return worker.fetch(new Request(url), assets);
}

test('every page loads Logdash from bestboy.dev/tony, and every download link sits in a named place (src/lib/track.ts)', () => {
	for (const path of htmlPaths) {
		const html = read(htmlFile(path));
		assert.match(html, /<script defer="" src="\/tony\/_ld\/script\.js"/u, path);
		assert.match(html, new RegExp(`data-site="${LOGDASH_SITE}"`, 'u'), path);
		assert.match(html, /data-endpoint="\/tony\/_ld\/events"/u, path);
	}
	// The download links in order, each in the place opened last before it: the bar, the hero, the close, the footer.
	// The browser check of the real nesting is `closest()` in track.ts; this keeps a link from losing its place.
	const home = read('index.html');
	const tags = [...home.matchAll(new RegExp(`data-place="([\\w-]+)"|<section id="([\\w-]+)"|href="${DOWNLOAD_URL}"`, 'gu'))];
	const found: string[] = [];
	let place = 'page';
	for (const [match, data, section] of tags)
		if (match.startsWith('href')) found.push(place);
		else place = data ?? section ?? place;
	assert.deepEqual(found, ['bar', 'hero', 'start', 'footer']);
});

test('the worker refuses Logdash events that are not from a Tony page', async () => {
	const send = (body: object, type = 'application/json') =>
		worker.fetch(
			new Request(`${SITE}/_ld/events`, { method: 'POST', headers: { 'Content-Type': type }, body: JSON.stringify(body) }),
			assets,
		);
	const event = { name: 'pageview', path: '/tony' };
	const batch = (events: object[]) => ({ siteId: LOGDASH_SITE, events });
	assert.equal((await send(batch([event]), 'text/plain')).status, 415);
	assert.equal((await send({ siteId: '0'.repeat(24), events: [event] })).status, 400);
	assert.equal((await send(batch([event, { ...event, path: '/grip' }]))).status, 400);
	assert.equal((await send(batch([]))).status, 400);
	assert.equal((await send(batch(Array(21).fill(event)))).status, 400);
	const big = await send(batch([{ ...event, pad: '€'.repeat(11000) }]));
	assert.equal(big.status, 413);
	assert.equal(big.headers.get('Cache-Control'), 'no-store');
});

test('the worker marks every host but bestboy.dev noindex and never sets cookies', async () => {
	const canonical = await get('https://bestboy.dev/tony/docs');
	assert.equal(canonical.headers.get('X-Robots-Tag'), null);
	assert.equal(canonical.headers.get('Set-Cookie'), null);
	const preview = await get('https://tony-site.bestboy.workers.dev/tony/docs');
	assert.equal(preview.headers.get('X-Robots-Tag'), 'noindex');
});

test('the worker drops trailing slashes with a permanent redirect', async () => {
	const response = await get('https://bestboy.dev/tony/docs/install/?x=1');
	assert.equal(response.status, 301);
	assert.equal(response.headers.get('Location'), 'https://bestboy.dev/tony/docs/install?x=1');
	assert.equal((await get('https://bestboy.dev/tony/')).headers.get('Location'), SITE);
});

test('the worker caches immutable assets for a year and lets pages revalidate in the background', async () => {
	const asset = await get('https://bestboy.dev/tony/_app/immutable/assets/0.abc.css');
	assert.equal(asset.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
	const swr = 'public, max-age=0, stale-while-revalidate=86400';
	for (const path of ['', '/docs/install', '/docs/install/__data.json', '/__data.json']) {
		assert.equal((await get(`${SITE}${path}`)).headers.get('Cache-Control'), swr, path);
	}
	assert.equal((await get(`${SITE}/docs/install.md`)).headers.get('Cache-Control'), null);
	assert.equal((await get(`${SITE}/llms.txt`)).headers.get('Cache-Control'), null);
});

test('every content page is prerendered as a page and as client navigation data', () => {
	for (const path of docPaths) {
		assert.ok(existsSync(join(build, htmlFile(path))), path);
		assert.ok(existsSync(join(build, path.slice(1), '__data.json')), path);
	}
});

test('the Open Graph image is a render of the hero as it is now', () => {
	const rendered = readFileSync(SUMS, 'utf8');
	const now = sums();
	const lines = (text: string): Set<string> => new Set(text.split('\n'));
	const changed = new Set([...lines(rendered).symmetricDifference(lines(now))].map((line) => line.slice(66)));
	assert.equal(
		now,
		rendered,
		`${[...changed].join(', ')} changed since og.png was rendered: run \`pnpm og\` in site/ to render it again`,
	);
});

test('every page shares the 1200x630 Open Graph image at a URL named by its content, and says what it shows', () => {
	const png = readFileSync(IMAGE);
	assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20)], [1200, 630]);
	const headline = /<h1[^>]*>([\s\S]*?)<\/h1>/u
		.exec(read('og.html'))?.[1]
		?.replace(/<[^>]+>/gu, '')
		.replace(/\s+/gu, ' ')
		.trim();
	assert.ok(headline);
	for (const path of [...htmlPaths, '/404']) {
		const html = read(htmlFile(path));
		const [image = ''] = all(html, /<meta property="og:image" content="([^"]+)"/gu);
		assert.match(image, /^https:\/\/bestboy\.dev\/tony\/_app\/immutable\/assets\/og\.[\w-]+\.png$/u, path);
		assert.deepEqual(readFileSync(join(build, image.slice(SITE.length + 1))), png, path);
		assert.deepEqual(all(html, /<meta name="twitter:image" content="([^"]+)"/gu), [image], path);
		assert.match(html, /<meta property="og:image:width" content="1200"/u, path);
		assert.match(html, /<meta property="og:image:height" content="630"/u, path);
		assert.match(html, /<meta name="twitter:card" content="summary_large_image"/u, path);
		const alts = all(html, /<meta (?:property="og:image:alt"|name="twitter:image:alt") content="([^"]+)"/gu);
		assert.equal(alts.length, 2, path);
		for (const alt of alts)
			assert.ok(alt.includes(headline), `${path}: the image's alt in src/lib/Head.svelte leaves out “${headline}”`);
	}
});
