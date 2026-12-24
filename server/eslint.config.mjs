// Lint rules: fsguard's enforcement (fsguard.eslint.config.mjs, copied from enforce/node of the
// pinned fsguard release) keeps every file access of the server behind its Guard. Tests may
// touch the file system directly to set up what they attack.
import tseslint from 'typescript-eslint';
import fsguard from './fsguard.eslint.config.mjs';

export default [
  { ignores: ['dist/**', 'node_modules/**', 'test/**'] },
  ...fsguard,
  { files: ['**/*.{ts,mts,cts,tsx}'], languageOptions: { parser: tseslint.parser } },
];
