// The download links of the front page come from the latest published
// release, read once at build time, so they name real files and never go
// stale. GitHub's "latest release" is never a draft and never a
// pre-release. A draft's files answer 404, so a draft must never be on the
// site.
//
// BENCHBAR_RELEASE_TAG (v0.9.1) builds for that release, as the docs
// workflow does on `release: published`. GITHUB_TOKEN, when set, lifts the
// API's rate limit. Without an answer from GitHub (offline, rate limited)
// the build goes on and every button opens the latest release's page,
// which is still correct, only one click longer.
const REPO = 'askysh/benchbar';
const RELEASES = `https://github.com/${REPO}/releases`;

const fileNames = (version) => ({
  dmg: `BenchBar-${version}.dmg`,
  windowsAmd64: `benchbar-windows-${version}-amd64.zip`,
  windowsArm64: `benchbar-windows-${version}-arm64.zip`,
  cli: `benchbar-cli-${version}.tar.gz`,
});

async function ask() {
  const tag = process.env.BENCHBAR_RELEASE_TAG;
  const path = tag ? `tags/${encodeURIComponent(tag)}` : 'latest';
  const headers = { accept: 'application/vnd.github+json' };
  if (process.env.GITHUB_TOKEN) headers.authorization = `Bearer ${process.env.GITHUB_TOKEN}`;
  try {
    const answer = await fetch(`https://api.github.com/repos/${REPO}/releases/${path}`, { headers });
    if (!answer.ok) {
      console.warn(`release: GitHub answered ${answer.status} for releases/${path}`);
      return null;
    }
    return await answer.json();
  } catch (error) {
    console.warn(`release: no answer from GitHub (${error.message})`);
    return null;
  }
}

async function load() {
  const release = await ask();
  if (!release) {
    console.warn('release: the download buttons open the latest release page');
    return { version: '', tag: '', page: `${RELEASES}/latest`, date: '', files: {} };
  }
  // the tag route also answers for a draft or a pre-release: refuse both
  if (release.draft || release.prerelease) {
    throw new Error(`release: ${release.tag_name} is a draft or a pre-release, and the site only offers a published release`);
  }
  const version = release.tag_name.replace(/^v/, '');
  const page = `${RELEASES}/tag/${release.tag_name}`;
  const present = new Set((release.assets ?? []).map((a) => a.name));
  const files = {};
  for (const [key, name] of Object.entries(fileNames(version))) {
    if (present.has(name)) {
      files[key] = { name, url: `${RELEASES}/download/${release.tag_name}/${name}` };
    } else {
      // the Windows files are attached by their own workflow, a little later
      console.warn(`release: ${release.tag_name} has no ${name}, its button opens the release page`);
    }
  }
  if (!files.dmg) throw new Error(`release: ${release.tag_name} has no ${fileNames(version).dmg}`);
  const date = (release.published_at ?? '').slice(0, 10);
  console.log(`release: the front page offers ${release.tag_name} (${Object.keys(files).join(', ')})`);
  return { version, tag: release.tag_name, page, date, files };
}

let cached;
export const latestRelease = () => (cached ??= load());
