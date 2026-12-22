# PhotoStudio Suite — Kompletní uživatelská příručka (v3.8.61)

## Obsah
1. [Celý fotografický postup krok za krokem](#1-celý-fotografický-postup-krok-za-krokem)
2. [PhotoSort — Import z karty a rychlé třídění](#2-photosort--import-z-karty-a-rychlé-třídění)
3. [PhotoLeader — Katalog, klíčová slova, mapa a prezentace](#3-photoleader--katalog-klíčová-slova-mapa-a-prezentace)
4. [PhotoLab — 32-bitový RAW a JPEG editor](#4-photolab--32-bitový-raw-a-jpeg-editor)
5. [PhotoDenoise — Neuronové AI odšumění a trénování profilů snímače](#5-photodenoise--neuronové-ai-odšumění-a-trénování-profilů-snímače)
6. [PhotoPrint — Tiskové studio pro více fotografií na arch](#6-photoprint--tiskové-studio-pro-více-fotografií-na-arch)
7. [PhotoView — Rychlý prohlížeč fotografií](#7-photoview--rychlý-prohlížeč-fotografií)

---

## 1. Celý fotografický postup krok za krokem

**PhotoStudio Suite** pracuje nad otevřenými standardními soubory (`RAW`, `JPEG`, `DNG`, `.xmp` a `.photolab.json` sidecary), takže všechny aplikace na sebe plynule navazují bez uzamčení do proprietární databáze:

1. **Import a vytřídění (`PhotoSort`):** Načtěte SD kartu, aplikace automaticky spáruje `RAW + JPEG`, ohodnoťte povedené snímky (`1–5★`) nebo označte nepovedené (`X`) a jedním kliknutím přeneste vybrané snímky do archivu s přejmenováním podle data a času pořízení.
2. **Katalogizace a prezentace (`PhotoLeader`):** Procházejte složky, přiřazujte hierarchická klíčová slova, doplňujte GPS souřadnice na mapě, promítejte prezentace ve fullscreenu (`F11`) a otevírejte vybrané snímky přímo v `PhotoLab`, `PhotoDenoise` nebo `PhotoPrint`.
3. **AI odšumění a vyvolání (`PhotoLab` / `PhotoDenoise`):** Odšuměte RAW snímky na úrovni surových dat senzoru (**AI Sensor Denoise**), aplikujte optické korekce **Lensfun**, vyvolejte tóny pomocí **Exposure** a **AgX Tone Mapping**, dolaďte detaily přes lokální masky a vyexportujte barevně řízené sRGB JPEG nebo 16-bitové TIFF soubory.
4. **Tisk a rychlé prohlížení (`PhotoPrint` / `PhotoView`):** Vyskládejte více fotografií na tiskový arch s přesnými rozměry v milimetrech nebo si hotovou složku prohlédněte v `PhotoView`.

---

## 2. PhotoSort — Import z karty a rychlé třídění

- **Automatické párování RAW + JPEG:** Soubory se stejným názvem (např. `IMG_1234.CR3` + `IMG_1234.JPG`) se zobrazují jako jedna položka — hodnocení i smazání se projeví na obou souborech současně.
- **Okamžité náhledy:** Využívá vestavěné náhledy v RAW souborech pro bleskové přepínání bez čekání na demosaicing.
- **Lupa 1:1 (`Z` / dvojklik LMB / prostřední tlačítko):** Ověřte ostrost oka nebo detailu jedním kliknutím; kolečko myši mění zvětšení (`100 % – 400 %`). Při zobrazení `1:1 Fit` listujete mezi snímky šipkami `Vlevo / Vpravo` nebo `Mezerníkem / BackSpace`.
- **Hromadný přenos a přejmenování:** Zkopíruje nebo přesune vybrané/ohodnocené snímky do cílové složky se sjednoceným názvem `RRRR-MM-DD_HH-MM-SS`.

---

## 3. PhotoLeader — Katalog, klíčová slova, mapa a prezentace

- **Mřížka knihovny a inspektor metadat:** Rychlé filtrování podle počtu hvězdiček (`1★+` až `5★`), klíčových slov, textu i EXIF údajů (fotoaparát, objektiv, čas, clona, ISO, ohnisko).
- **Systémová schránka (`Ctrl+C` / `Ctrl+X`):** Zkopíruje nebo vyjmout označené položky (automaticky včetně spárovaných `RAW + JPEG + .xmp`) přímo do systémové schránky — můžete je okamžitě vložit (`Ctrl+V`) do Správce souborů (Nautilus) nebo jiné složky.
- **Hierarchická klíčová slova a XMP synchronizace:** Víceúrovňové tagy (např. `Příroda|Ptáci|Mlynařík`) a hodnocení (`1–5★`, `0` zrušit) se zapisují přímo do `.xmp` sidecarů i metadat JPEG.
- **Interaktivní GPS mapa (`libshumate`):** Zobrazení polohy snímků na mapě OpenStreetMap a snadné přiřazení GPS souřadnic kliknutím do mapy.
- **Detail & Loupe a Prezentace (`S` / `B`):**
  - V mřížce i v detailu můžete listovat pomocí `Mezerníku` / `BackSpace` i šipek; dvojklik LMB přepíná mezi mřížkou a detailem.
  - V horní liště detailu zvolíte interval prezentace (**`1s / 2s / 3s / 5s / 8s`**), efekt **Ken Burns (`B`)** a režim celé obrazovky **Fullscreen (`F11`)** — ve Fullscreenu i při spuštěné prezentaci se pozadí kolem fotografie automaticky přepne na **čistě černou (`#000000`)**.

---

## 4. PhotoLab — 32-bitový RAW a JPEG editor

### Lineární pipeline v 32-bitové přesnosti (OpenCL GPU + OpenMP)
1. **0. AI Sensor Denoise:** Neuronové odstranění šumu na úrovni surových dat senzoru pomocí profilů `.onnx` + `.pdcal` natrénovaných v `PhotoDenoise`. Funguje pro RAW soubory (`Off`, `Export Only`, `Active in Preview`); u hotových JPEGů se automaticky přeskočí.
2. **1. Lens Correction (Lensfun):** Automatická korekce chromatické aberace (TCA), vinětace a zkreslení objektivu podle EXIF.
3. **2. Crop & 3. Rotate / Perspective:** Interaktivní ořez se zámkem poměru stran, narovnání horizontu i svislé/vodorovné perspektivy.
4. **4. White Balance:** Vyvážení bílé v lineárním prostoru (`1400 K – 12000 K` a `Tint`).
5. **5. Exposure & Highlights:** Expozice v `EV`, komprese přepalů, prokreslení stínů a černý bod (podporuje více vrstev přes `+`).
6. **6. AgX Tone Mapping:** Filmová tonální křivka s přirozenou desaturací jasných světel a oblohy.
7. **7. Color Balance:** Živost (`Vibrance`), sytost a tónování stínů a světel (podporuje více vrstev přes `+`).
8. **8. Local Contrast:** Kladné hodnoty zvýrazní kresbu peří/srsti, záporné hodnoty (`-0,25` až `-0,85`) na invertované masce kolem objektu jemně rozpustí rušivé pozadí do krémového bokehu (podporuje více vrstev přes `+`).
9. **9. Denoise & 10. Sharpen:** Dočištění jasového/barevného šumu a doostření hran bez zvýraznění šumu v pozadí (podporuje více vrstev přes `+`).

### Lokální masky a oko viditelnosti v hlavičce modulu
- Moduly **5–10** i každá přidaná vrstva (`+`) obsahují vlastní maskování: **Kruhový gradient (Elipsa)**, **Lineární gradient**, **Štětec**, **Parametrickou masku (`Jz / hz`)** a **Uzavřenou křivku (Path)**.
- Prostorovou masku lze kombinovat s rozsahem jasu (**`Jz Min / Max / Feather`**) a kruhovým voličem odstínu **360° Hue Ring** (tažením po kruhu volíte středový odstín, kolečkem myši šířku záběru).
- **Přepínač oka v hlavičce modulu:** Jakmile má modul nebo přidaná vrstva aktivní masku, objeví se přímo vedle jejího názvu v hlavičce **ikona oka**. Kliknutím na ni (i když je modul sbalený!) zobrazíte žluté překrytí masky a její úchyty na plátně (exkluzivní režim — vždy svítí nejvýše jedno oko).

### Uživatelské presety a Správce presetů
- **Uložení presetu (`+`):** Vyberte, které z 11 modulů se mají uložit, a ponechte zaškrtnutou volbu **Reset unchecked modules to default when applying** (při aplikaci presetu se nezaškrtnuté moduly vrátí do výchozího stavu, takže se nepřenáší starý ořez ani masky).
- **Správce presetů (`⚙`):** Umožňuje jedním kliknutím **aktualizovat** uložený preset podle právě otevřené fotky, **přejmenovat** ho nebo **smazat**.

---

## 5. PhotoDenoise — Neuronové AI odšumění a trénování profilů snímače

- **Akcelerace NVIDIA CUDA GPU a CPU:** Využívá izolované prostředí Pythonu (`~/.local/share/photodenoise/venv`) s ONNX Runtime nastavené na 2 kliknutí přes **Setup AI Env**.
- **Dělený náhled (Split Loupe):** Porovnejte zašuměný RAW s výsledkem AI odšumění při zvětšení `100 % – 400 %` s posuvníky `Denoise Strength (%)` a `Detail & Edges (%)`.
- **Kalibrace snímače a trénování vlastního modelu:** Vyfoťte ze stativu dvojici snímků stejné scény (čisté základní ISO 100 + vysoké ISO 6400/12800), změřte charakteristiku šumu (`.pdcal`) a natrénujte vlastní neuronovou síť (`.onnx`) přímo pro váš fotoaparát — profil se automaticky sdílí s **PhotoLab**.
- **Dávkový export do 16-bit DNG (`Ctrl+E`):** Uloží vyčištěné lineární DNG soubory (`*_denoised.dng`) se zachováním všech EXIF/XMP metadat.

---

## 6. PhotoPrint — Tiskové studio pro více fotografií na arch

- **Výběr snímků (`Select Photos`):** Procházení složek (`Šipky` nebo `Mezerník / BackSpace`), označování fotek k tisku (`M` / `0`) a rychlá kontrola ostrosti obousměrným dvojklikem LMB (`Select Photos` ↔ `Detail & Loupe`).
- **Skladba tiskového archu:** Rozmístění 1, 2, 4 nebo libovolné mřížky fotografií na papír s přesným zadáním rozměrů, okrajů, mezer a přímým tiskem (`Ctrl+P`).

---

## 7. PhotoView — Rychlý prohlížeč fotografií

- Okamžité otevírání jednotlivých snímků i celých složek (včetně náhledů z RAW souborů).
- Plynulé zoomování ke kurzoru, prezentace `Slideshow (S)` s volbou intervalu **`1s / 2s / 3s / 5s / 8s`** a pohybem **Ken Burns (`B`)**, automatické čistě černé pozadí (`#000000`) ve Fullscreenu (`F11`) a prezentaci, kopírování do systémové schránky (`Ctrl+C`) a přímý tisk (`Ctrl+P`).
