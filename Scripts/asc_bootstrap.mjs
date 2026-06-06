#!/usr/bin/env node
//
// SightQuick — App Store Connect bootstrap.
//
// Idempotent: registers the bundle ID, locates (or guides creation of) the app
// record, and creates the three consumable credit IAP products + localizations.
// Re-runnable — anything that already exists is left untouched.
//
// Requires the same ASC API key as the screenshot/CI pipeline:
//   ASC_API_KEY_ID, ASC_API_ISSUER_ID, and
//   ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8
//
// Usage:  node Scripts/asc_bootstrap.mjs
//         DRY_RUN=1 node Scripts/asc_bootstrap.mjs   (read-only)

import { homedir } from 'node:os';
import { join } from 'node:path';
import { makeToken, asc, resolveApp } from '../../_shared/rocket/lib/asc.mjs';

const BUNDLE_ID = 'com.blainemiller.SightQuick';
const APP_NAME = 'SightQuick';
const PRIMARY_LOCALE = 'en-US';
const DRY = process.env.DRY_RUN === '1';

const PRODUCTS = [
  { productId: 'com.blainemiller.SightQuick.credits1', name: '1 Target Credit', credits: 1, usd: '1.99' },
  { productId: 'com.blainemiller.SightQuick.credits5', name: '5 Target Credits', credits: 5, usd: '8.99' },
  { productId: 'com.blainemiller.SightQuick.credits20', name: '20 Target Credits', credits: 20, usd: '29.99' },
];

// Products to remove (deactivate) if they still exist from an earlier pricing.
const OBSOLETE = ['com.blainemiller.SightQuick.credits50'];

const BASE_TERRITORY = 'USA';

function env(name) {
  const v = process.env[name];
  if (!v) {
    console.error(`✗ Missing ${name}. Add it to your shell (see _shared/README.md).`);
    process.exit(2);
  }
  return v;
}

const log = (...a) => console.log(...a);
const step = (s) => log(`\n▸ ${s}`);

// Follow ASC pagination (data.links.next) and return the merged data array.
async function getAll(api, path, max = 4000) {
  let out = [];
  let next = path;
  while (next && out.length < max) {
    const rel = next.startsWith('http') ? next.slice(next.indexOf('/v')) : next;
    const page = await api.get(rel);
    out = out.concat(page.data || []);
    next = page.links?.next || null;
  }
  return out;
}

// The IAP's current USD customer price, or null if unpriced.
async function currentPrice(api, iapId) {
  const sched = await api.get(`/v2/inAppPurchases/${iapId}/iapPriceSchedule`).catch(() => null);
  if (!sched?.data) return null;
  const prices = await api.get(
    `/v1/inAppPurchasePriceSchedules/${sched.data.id}/manualPrices?include=inAppPurchasePricePoint&limit=50&fields[inAppPurchasePricePoints]=customerPrice`
  ).catch(() => null);
  const point = (prices?.included || []).find((i) => i.type === 'inAppPurchasePricePoints');
  return point?.attributes?.customerPrice ?? null;
}

// Set a permanent USD price for an IAP via a manual price schedule.
// Idempotent: re-prices only when the current price differs from the target.
async function ensurePrice(api, iapId, usd) {
  const now = await currentPrice(api, iapId);
  if (now === usd) { log(`    price already $${usd}`); return; }

  const points = await getAll(
    api,
    `/v2/inAppPurchases/${iapId}/pricePoints?filter[territory]=${BASE_TERRITORY}&limit=200`
  );
  const point = points.find((p) => p.attributes?.customerPrice === usd);
  if (!point) {
    log(`    ⚠ no ${BASE_TERRITORY} price point == $${usd} (set the price manually in ASC)`);
    return;
  }
  if (DRY) { log(`    would set $${usd} (point ${point.id})`); return; }

  await api.post('/v1/inAppPurchasePriceSchedules', {
    data: {
      type: 'inAppPurchasePriceSchedules',
      relationships: {
        inAppPurchase: { data: { type: 'inAppPurchases', id: iapId } },
        baseTerritory: { data: { type: 'territories', id: BASE_TERRITORY } },
        manualPrices: { data: [{ type: 'inAppPurchasePrices', id: '${new-price}' }] },
      },
    },
    included: [
      {
        type: 'inAppPurchasePrices',
        id: '${new-price}',
        attributes: { startDate: null },
        relationships: {
          inAppPurchasePricePoint: {
            data: { type: 'inAppPurchasePricePoints', id: point.id },
          },
        },
      },
    ],
  });
  log(`    ✓ price set to $${usd}`);
}

async function main() {
  const keyId = env('ASC_API_KEY_ID');
  const issuerId = env('ASC_API_ISSUER_ID');
  const keyPath = join(homedir(), '.appstoreconnect', 'private_keys', `AuthKey_${keyId}.p8`);

  log(`SightQuick ASC bootstrap${DRY ? ' (DRY RUN)' : ''}`);
  log(`  bundle: ${BUNDLE_ID}`);
  log(`  key:    ${keyId}`);

  const token = await makeToken({ keyPath, keyId, issuerId });
  const api = asc(token);

  // 1. Bundle ID -------------------------------------------------------------
  step('Bundle ID');
  const existingBundle = await api.get(
    `/v1/bundleIds?filter[identifier]=${encodeURIComponent(BUNDLE_ID)}&limit=1`
  );
  if (existingBundle.data?.length) {
    log(`  ✓ already registered (${existingBundle.data[0].id})`);
  } else if (DRY) {
    log('  would create bundle ID');
  } else {
    const created = await api.post('/v1/bundleIds', {
      data: {
        type: 'bundleIds',
        attributes: { identifier: BUNDLE_ID, name: APP_NAME, platform: 'IOS', seedId: undefined },
      },
    });
    log(`  ✓ created bundle ID (${created.data.id})`);
  }

  // 2. App record ------------------------------------------------------------
  step('App record');
  let app = await resolveApp(api, BUNDLE_ID);
  if (app) {
    log(`  ✓ found app "${app.attributes.name}" (${app.id})`);
  } else {
    // The public ASC API cannot create the initial app record. Guide the user.
    log('  ⚠ No app record found for this bundle ID.');
    log('    Apple does not allow creating the initial app via the API. Create it once:');
    log('      • Xcode → Product → Archive → Distribute (it offers to create the app), or');
    log('      • App Store Connect → Apps → + → New App');
    log(`        Name: ${APP_NAME}  ·  Bundle ID: ${BUNDLE_ID}  ·  Platform: iOS`);
    log('    Then re-run this script to create the IAP products.');
    log('\n✓ Bundle ID is ready. IAP creation deferred until the app record exists.');
    return;
  }

  // 3. Consumable IAP products ----------------------------------------------
  step('In-app purchases');
  const existing = await api.get(
    `/v1/apps/${app.id}/inAppPurchasesV2?limit=200&fields[inAppPurchases]=productId,name`
  );
  const byProductId = new Map((existing.data || []).map((p) => [p.attributes.productId, p]));

  for (const product of PRODUCTS) {
    let iapId = byProductId.get(product.productId)?.id;
    if (iapId) {
      log(`  ✓ ${product.productId} exists`);
    } else if (DRY) {
      log(`  would create ${product.productId} ($${product.usd})`);
      continue;
    } else {
      const created = await api.post('/v2/inAppPurchases', {
        data: {
          type: 'inAppPurchases',
          attributes: {
            name: product.name,
            productId: product.productId,
            inAppPurchaseType: 'CONSUMABLE',
            reviewNote: 'Print-credit pack. Each credit generates one printable zeroing target.',
          },
          relationships: { app: { data: { type: 'apps', id: app.id } } },
        },
      });
      iapId = created.data.id;
      await api.post('/v1/inAppPurchaseLocalizations', {
        data: {
          type: 'inAppPurchaseLocalizations',
          attributes: {
            locale: PRIMARY_LOCALE,
            name: product.name,
            description: `${product.credits} print credits — ${product.credits} zeroing targets.`,
          },
          relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iapId } } },
        },
      });
      log(`  ✓ created ${product.productId} (${iapId}) + ${PRIMARY_LOCALE} localization`);
    }
    // Set the price (idempotent).
    await ensurePrice(api, iapId, product.usd);
  }

  // Remove products from an earlier pricing scheme.
  for (const obsolete of OBSOLETE) {
    const ex = byProductId.get(obsolete);
    if (!ex) continue;
    if (DRY) { log(`  would remove ${obsolete}`); continue; }
    try {
      await api.del(`/v2/inAppPurchases/${ex.id}`);
      log(`  ✓ removed ${obsolete}`);
    } catch (e) {
      log(`  ⚠ couldn't remove ${obsolete}: ${e.message}`);
    }
  }

  log('\n✓ Done.');
  log('  Note: if an IAP review screenshot is required, add it in ASC before submitting.');
}

main().catch((e) => {
  console.error(`\n✗ ${e.message}`);
  process.exit(1);
});
