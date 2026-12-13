#!/usr/bin/env node
// Génère les tokens du Design System pour Flutter (Dart) et l'admin Web (CSS)
// à partir de packages/design_tokens/tokens.json.
// Usage : node scripts/generate-tokens.mjs [--check]
//   --check : échoue si les fichiers générés ne correspondent pas à la source (CI).
import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const tokens = JSON.parse(readFileSync(resolve(root, 'packages/design_tokens/tokens.json'), 'utf8'));
const check = process.argv.includes('--check');
const header = 'GÉNÉRÉ par scripts/generate-tokens.mjs depuis packages/design_tokens/tokens.json — ne pas modifier.';

const kebab = (s) => s.replace(/([a-z0-9])([A-Z])/g, '$1-$2').toLowerCase();
const hexToArgb = (hex) => `0xFF${hex.replace('#', '').toUpperCase()}`;
const entries = (group) => Object.entries(tokens[group]);

function dart() {
  const l = [`// ${header}`, '// ignore_for_file: public_member_api_docs', '', "import 'package:flutter/widgets.dart';", ''];
  l.push('abstract final class MmColors {');
  for (const [k, t] of entries('color')) {
    if (t.description) l.push(`  /// ${t.description}`);
    l.push(`  static const Color ${k} = Color(${hexToArgb(t.value)});`);
  }
  l.push('}', '', 'abstract final class MmFonts {');
  for (const [k, t] of entries('font')) l.push(`  static const String ${k} = '${t.value}';`);
  l.push('}', '', 'abstract final class MmFontSizes {');
  for (const [k, t] of entries('fontSize')) l.push(`  static const double ${k} = ${t.value};`);
  l.push('}', '', 'abstract final class MmSpace {');
  for (const [k, t] of entries('space')) l.push(`  static const double ${k} = ${t.value};`);
  l.push('}', '', 'abstract final class MmRadius {');
  for (const [k, t] of entries('radius')) l.push(`  static const double ${k} = ${t.value};`);
  l.push('}', '', 'abstract final class MmShadows {');
  for (const [k, t] of entries('shadow')) {
    const { y, blur, alpha } = t.value;
    l.push(`  static const List<BoxShadow> ${k} = [`);
    l.push(`    BoxShadow(color: Color.fromRGBO(17, 24, 39, ${alpha}), offset: Offset(0, ${y}), blurRadius: ${blur}),`);
    l.push('  ];');
  }
  l.push('}', '', 'abstract final class MmMotion {');
  for (const [k, t] of entries('motion')) {
    if (t.description) l.push(`  /// ${t.description}`);
    l.push(`  static const Duration ${k} = Duration(milliseconds: ${t.value});`);
  }
  l.push('}', '', 'abstract final class MmSizes {');
  for (const [k, t] of entries('size')) l.push(`  static const double ${k} = ${t.value};`);
  l.push('}', '');
  return l.join('\n');
}

function css() {
  const l = [`/* ${header} */`, ':root {'];
  for (const [k, t] of entries('color')) l.push(`  --mm-color-${kebab(k)}: ${t.value};`);
  for (const [k, t] of entries('font')) l.push(`  --mm-font-${kebab(k)}: '${t.value}', system-ui, sans-serif;`);
  for (const [k, t] of entries('fontSize')) l.push(`  --mm-font-size-${kebab(k)}: ${t.value}px;`);
  for (const [k, t] of entries('space')) l.push(`  --mm-space-${k.slice(1)}: ${t.value}px;`);
  for (const [k, t] of entries('radius')) l.push(`  --mm-radius-${k}: ${t.value}px;`);
  for (const [k, t] of entries('shadow')) {
    const { y, blur, alpha } = t.value;
    l.push(`  --mm-shadow-${k}: 0 ${y}px ${blur}px rgba(17, 24, 39, ${alpha});`);
  }
  for (const [k, t] of entries('motion')) l.push(`  --mm-motion-${k}: ${t.value}ms;`);
  for (const [k, t] of entries('size')) l.push(`  --mm-size-${kebab(k)}: ${t.value}px;`);
  l.push('}', '');
  return l.join('\n');
}

const outputs = [
  ['apps/mobile/lib/design_system/tokens.g.dart', dart()],
  ['apps/admin_web/src/styles/tokens.css', css()],
];

let stale = false;
for (const [rel, content] of outputs) {
  const path = resolve(root, rel);
  if (check) {
    if (!existsSync(path) || readFileSync(path, 'utf8') !== content) {
      console.error(`✗ ${rel} n'est pas à jour : exécuter node scripts/generate-tokens.mjs`);
      stale = true;
    }
  } else {
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, content);
    console.log(`✓ ${rel}`);
  }
}
if (stale) process.exit(1);
