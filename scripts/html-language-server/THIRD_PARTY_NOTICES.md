# Embedded language notices

`embedded_regions.mjs` adapts Code-OSS's HTML region projection at commit
`4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`. `embedded_javascript.mjs`
adapts the same release's embedded JavaScript service host and completion
mapping. See [LICENSE-Code-OSS.txt](LICENSE-Code-OSS.txt).

`jquery.d.ts` is the ambient jQuery declaration shipped with that HTML server.
It retains its original Apache-2.0 notice. See
[LICENSE-jquery.txt](LICENSE-jquery.txt).

The server uses the application's separately bundled TypeScript runtime.
The NPM lockfile identifies the dependencies installed alongside this server.

`php_symbols.json` contains the built-in PHP symbol records from the MIT-licensed
Code-OSS PHP language features extension at the same commit. The source commit
and SHA-256 of both input files are recorded in the catalog. See
[LICENSE-Code-OSS.txt](LICENSE-Code-OSS.txt).

`emmet_utilities.mjs` adapts the Emmet extension's evaluateMathExpression,
reflectCssValue and updateImageSize actions from the same Code-OSS commit
([MIT](LICENSE-Code-OSS.txt)). It uses @emmetio/math-expression 1.0.5 and
image-size 1.0.2 (MIT), with queue 6.0.2 (MIT) and inherits 2.0.4 (ISC).
