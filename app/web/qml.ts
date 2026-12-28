import { fileURLToPath } from 'node:url'
import type { Plugin } from 'vite'

// For the app and for the website (site/), which draw with the same maths.
export const shared = fileURLToPath(new URL('../../js/', import.meta.url))

/** js/*.js are QML libraries. As modules they need their two dots of QML turned round, and every top-level name exported. */
export function qmlLibraries(): Plugin {
  return {
    name: 'qml-libraries',
    enforce: 'pre',
    transform(code, id) {
      if (!id.startsWith(shared)) return null
      const names = [...code.matchAll(/^(?:function|const|let|var)\s+([A-Za-z_$][\w$]*)/gm)].map((m) => m[1])
      return {
        code: code.replace(/^\.pragma .*$/gm, '').replace(/^\.import "(.+?)" as (\w+)$/gm, 'import * as $2 from "./$1"')
          + `\nexport { ${names.join(', ')} }\n`,
        map: null,
      }
    },
  }
}
