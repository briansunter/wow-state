// Checks the post that goes out with a video: the text between the
// <!-- post --> and <!-- /post --> markers in POST.md.
//
//   bun tools/check-post.ts [POST.md] [copy-to.txt]
//
// Fails when the post is missing, still has a [bracketed] placeholder, or is
// over 280 as X counts it: a link counts 23, an emoji 2, most Latin text 1,
// and CJK and other wide scripts 2 per character. Prints the post and its count.
// When it passes and a second path is given, writes the post there as plain
// text: verify uses this to put the post beside the renders (in Google Drive).
import { existsSync, readFileSync, writeFileSync } from "node:fs";

const LIMIT = 280;
const LINK = 23;
const file = process.argv[2] ?? "POST.md";
const fail = (msg: string): never => {
	console.error(`post: ${msg}`);
	process.exit(1);
};

if (!existsSync(file)) fail(`${file} not found: write the post for this cut`);
const match = readFileSync(file, "utf8").match(/<!--\s*post\s*-->([\s\S]*?)<!--\s*\/post\s*-->/);
if (!match) fail(`${file} has no <!-- post --> … <!-- /post --> block`);
const post = match[1].trim().normalize("NFC");
if (!post) fail("the post is empty");
const placeholder = post.match(/\[[^\]\n]*\]/);
if (placeholder) fail(`replace the placeholder ${placeholder[0].slice(0, 40)}`);

// X turns these into links of fixed length. Naked domains only for common TLDs.
const TLDS = "com|net|org|io|ai|app|dev|co|me|so|sh|xyz|gg|tv|fm|us|uk|ca|de|page|site|store|shop|link|to|ly";
const url = new RegExp(`(?:https?://\\S+|\\b(?:[a-z0-9-]+\\.)+(?:${TLDS})\\b(?:/\\S*)?)`, "gi");
const links: string[] = [];
const rest = post.replace(url, (m) => {
	const trail = m.match(/[.,!?;:'")\]]+$/)?.[0] ?? "";
	links.push(m.slice(0, m.length - trail.length));
	return `\u0000${trail}`;
});

// X's weights: 1 for these code point ranges, 2 for everything else.
const light = (cp: number) =>
	cp <= 4351 || (cp >= 8192 && cp <= 8205) || (cp >= 8208 && cp <= 8223) || (cp >= 8242 && cp <= 8247);
let count = 0;
for (const { segment } of new Intl.Segmenter("en", { granularity: "grapheme" }).segment(rest)) {
	if (segment === "\u0000") count += LINK;
	else if (/\p{Extended_Pictographic}/u.test(segment)) count += 2;
	else for (const ch of segment) count += light(ch.codePointAt(0) ?? 0) ? 1 : 2;
}

console.log(post);
console.log(`\npost: ${count}/${LIMIT}${links.length ? ` (links counted as ${LINK}: ${links.join(", ")})` : ""}`);
if (count > LIMIT) fail(`${count - LIMIT} over the limit: cut words, not the link`);
const copyTo = process.argv[3];
if (copyTo) {
	writeFileSync(copyTo, `${post}\n`);
	console.log(`post: copied to ${copyTo}`);
}
