#!/usr/bin/env node
//
// SightQuick — attach the latest processed build to the 1.0.0 version and
// submit it for App Review. Idempotent: re-running after submission reports
// the existing state instead of failing.
//
// Usage:  node Scripts/asc_submit.mjs <buildNumber>
//   (waits for ASC processing of that build, up to ~30 minutes)

import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import {
  makeToken, asc, resolveApp, versionByString,
  buildsForVersion, attachBuildToVersion, versionBuild, submitVersionForReview,
} from '../../_shared/rocket/lib/asc.mjs';

const BUNDLE_ID = 'com.blainemiller.SightQuick';
const MARKETING_VERSION = '1.0.0';
const PLATFORM = 'IOS';
const BUILD_NUMBER = process.argv[2];
if (!BUILD_NUMBER) { console.error('usage: asc_submit.mjs <buildNumber>'); process.exit(2); }

const cfg = JSON.parse(readFileSync(join(homedir(), '.rocket/config.json'), 'utf8'));
const token = await makeToken({ keyPath: cfg.ascKeyPath, keyId: cfg.ascKeyId, issuerId: cfg.ascIssuerId });
const api = asc(token);

const app = await resolveApp(api, BUNDLE_ID);
console.log(`▸ app ${app.id} (${BUNDLE_ID})`);

const version = await versionByString(api, app.id, PLATFORM, MARKETING_VERSION);
if (!version) { console.error(`✗ no ${MARKETING_VERSION} version on the app`); process.exit(1); }
console.log(`▸ version ${MARKETING_VERSION} → ${version.id} (${version.attributes.appStoreState})`);

// Wait for the uploaded build to finish processing (state VALID).
let build = null;
const deadline = Date.now() + 30 * 60 * 1000;
for (;;) {
  const builds = await buildsForVersion(api, app.id, PLATFORM, MARKETING_VERSION, BUILD_NUMBER);
  build = builds[0] || null;
  const state = build?.attributes?.processingState;
  if (state === 'VALID') break;
  if (state === 'FAILED' || state === 'INVALID') {
    console.error(`✗ build ${BUILD_NUMBER} processing state: ${state}`); process.exit(1);
  }
  if (Date.now() > deadline) { console.error('✗ timed out waiting for build processing'); process.exit(1); }
  console.log(`  … build ${BUILD_NUMBER} ${state ?? 'not visible yet'}; waiting 60s`);
  await new Promise((r) => setTimeout(r, 60_000));
}
console.log(`✓ build ${BUILD_NUMBER} processed (${build.id})`);

const attached = await versionBuild(api, version.id);
if (attached?.id === build.id) {
  console.log('▸ build already attached');
} else {
  await attachBuildToVersion(api, version.id, build.id);
  console.log('✓ build attached to 1.0.0');
}

await submitVersionForReview(api, app.id, PLATFORM, version.id, (m) => console.log(`  ${m}`));
console.log('✓ submitted for App Review');
