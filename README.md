# G-Sub

iPhone-app, ami a PlayStationön futó játékok angol feliratát kiolvassa és magyarra fordítja.
Az app közvetlenül, Remote Play kapcsolaton kapja meg a konzol képét: nem kell hozzá se PC, se Mac.

## Állapot

**0.1: kapcsolat és kép.** Az app párosítja a konzolt, fogadja a képet, megjeleníti, és alul kiírja a kiolvasott angol feliratot.
A magyar fordítás a következő lépés lesz.

## Hogyan készül az app?

A GitHub felhős Macje fordítja le minden feltöltés után (Actions › G-Sub iPhone).
A kész, aláíratlan `G-Sub.ipa` a futás oldalán, az *Artifacts* résznél tölthető le.
A telefonra Windowsról a Sideloadly programmal kerül fel, saját Apple-fiókkal aláírva.
Ingyenes Apple-fióknál hétnaponta újra fel kell tenni.

## Első használat

1. Jelentkezz be az appban a PlayStation-fiókodba (csak egyszer kell).
2. A PS5-ön: Beállítások › Rendszer › Távoli lejátszás: kapcsold be, majd válaszd az *Eszköz összekapcsolása* lehetőséget.
3. Az appban: *Konzol párosítása*, add meg a konzol IP-címét és a 8 jegyű kódot.
4. *Kapcsolódás*.

## Felépítés

- `engine/`: a Chiaki Remote Play motor (chiaki-ng alapú, iOS-re igazított változat) fordítása iPhone-ra.
- `app/`: a G-Sub saját kódja (SwiftUI-felület, Objective-C híd, VideoToolbox-dekódolás, Vision-alapú szövegfelismerés).

## Licenc és felhasznált nyílt forrású összetevők

A G-Sub szabad szoftver, a GNU Affero General Public License 3.0 (AGPL-3.0) alatt (lásd: `LICENSE`).
A forráskód mindig nyilvánosan elérhető ebben a tárolóban.

A PlayStation-kapcsolatot a következő nyílt forrású munkák teszik lehetővé:

- **Chiaki**: Florian Märkl és közreműködői, AGPL-3.0 (OpenSSL-kivétellel)
- **chiaki-ng**: a Chiaki továbbfejlesztett változata, AGPL-3.0
- **Pylux**: a chiaki-ng iOS-re igazított változata (ForWard Technologies LLC), AGPL-3.0; a G-Sub ennek a motorját fordítja le (rögzített verzió: `engine/build-engine.sh`)
- a motor beépített könyvtárai: Mbed TLS, curl, nanopb, Jerasure, GF-Complete, Opus, json-c, miniupnpc (a saját licencük szerint)

A G-Sub felülete, szövegfelismerése, fordítási és tudásbázis-kezelő része, valamint a tévés G-Sub TV app saját fejlesztés.
A PlayStation, a PS5 és a DualSense a Sony Interactive Entertainment védjegyei; a G-Sub nem kapcsolódik hozzájuk, és nem általuk jóváhagyott termék.
A tudásbázisba betöltött feliratfájlok (pl. rajongói magyarítások) a fordítóik munkái: csak saját használatra valók, és nem részei ennek a tárolónak.
