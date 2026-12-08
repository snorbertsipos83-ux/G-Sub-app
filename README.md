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

A Chiaki motor az AGPL-3.0 licenc alatt áll, ezért a G-Sub kódja is ezt a licencet követi.
