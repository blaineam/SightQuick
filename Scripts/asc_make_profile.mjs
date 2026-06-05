#!/usr/bin/env node
//
// Creates (or reuses) a manually-managed iOS App Store provisioning profile for
// SightQuick via the App Store Connect API and installs it where xcodebuild's
// -exportArchive looks. This lets the local-CI lane sign the App Store build
// manually — the ASC API key isn't permitted for cloud signing.
//
// Requires: ASC_API_KEY_ID, ASC_API_ISSUER_ID, AuthKey_<id>.p8.
// Usage: node Scripts/asc_make_profile.mjs

import { homedir } from 'node:os';
import { join } from 'node:path';
import { writeFile, mkdir } from 'node:fs/promises';
import { makeToken, asc } from '../../_shared/rocket/lib/asc.mjs';

const BUNDLE_ID = 'com.blainemiller.SightQuick';
const PROFILE_NAME = 'SightQuick App Store';
const PROFILE_TYPE = 'IOS_APP_STORE';

function env(n) {
  const v = process.env[n];
  if (!v) { console.error(`✗ Missing ${n}`); process.exit(2); }
  return v;
}

async function main() {
  const keyId = env('ASC_API_KEY_ID');
  const issuerId = env('ASC_API_ISSUER_ID');
  const keyPath = join(homedir(), '.appstoreconnect', 'private_keys', `AuthKey_${keyId}.p8`);
  const api = asc(await makeToken({ keyPath, keyId, issuerId }));

  // Resolve bundle-id resource + a valid Apple Distribution certificate.
  const bundle = await api.get(`/v1/bundleIds?filter[identifier]=${encodeURIComponent(BUNDLE_ID)}&limit=1`);
  const bundleResId = bundle.data?.[0]?.id;
  if (!bundleResId) { console.error('✗ bundle id not registered — run asc_bootstrap.mjs first'); process.exit(1); }

  const certs = await api.get('/v1/certificates?limit=200');
  const dist = (certs.data || []).find((c) => c.attributes.certificateType === 'DISTRIBUTION');
  if (!dist) { console.error('✗ no Apple Distribution certificate found in the account'); process.exit(1); }

  // Reuse an existing profile of this name if present (delete stale → recreate
  // so the cert/bundle relationships are always fresh).
  const existing = await api.get(
    `/v1/profiles?filter[name]=${encodeURIComponent(PROFILE_NAME)}&limit=1`
  );
  if (existing.data?.length) {
    await api.del(`/v1/profiles/${existing.data[0].id}`).catch(() => {});
    console.log('• replaced existing profile');
  }

  const created = await api.post('/v1/profiles', {
    data: {
      type: 'profiles',
      attributes: { name: PROFILE_NAME, profileType: PROFILE_TYPE },
      relationships: {
        bundleId: { data: { type: 'bundleIds', id: bundleResId } },
        certificates: { data: [{ type: 'certificates', id: dist.id }] },
      },
    },
  });

  const { uuid, profileContent, name } = created.data.attributes;
  const dir = join(homedir(), 'Library', 'MobileDevice', 'Provisioning Profiles');
  await mkdir(dir, { recursive: true });
  const dest = join(dir, `${uuid}.mobileprovision`);
  await writeFile(dest, Buffer.from(profileContent, 'base64'));
  console.log(`✓ installed "${name}" (${uuid})`);
  console.log(`  cert: ${dist.attributes.displayName} (${dist.id})`);
  console.log(`  → ${dest}`);
}

main().catch((e) => { console.error(`✗ ${e.message}`); process.exit(1); });
