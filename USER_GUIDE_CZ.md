# PhotoStudio Suite — Kompletní uživatelská příručka (v3.8.128)

## 1. Celý fotografický postup krok za krokem

**PhotoStudio Suite** pracuje nad otevřenými standardními soubory (RAW, JPEG, DNG, .xmp a .photolab.json sidecary), takže všechny aplikace na sebe plynule navazují:

1. **Import a přejmenování (PhotoLeader):** Zkopírujte snímky z SD karty nebo složky do datovaných podsložek s přejmenováním podle EXIF šablon a kontrolou duplicit v katalogu.
2. **Rychlé vytřídění (PhotoSort):** Otevřete složku se sérií, zkontrolujte ostrost lupou 1:1 (Z), ohodnoťte povedené záběry (1–5★) a jedním stiskem Shift+Del smažte všechny nehodnocené páry (0★).
3. **Katalogizace, štítky a prezentace (PhotoLeader):** Přiřazujte hierarchická klíčová slova, upravujte čas pořízení, doplňujte GPS souřadnice na mapě OpenStreetMap, promítejte prezentace ve fullscreenu (F11) a odesílejte vybrané snímky do PhotoLab nebo PhotoPrint.
4. **AI odšumění a vyvolání (PhotoLab / PhotoDenoise):** Odšuměte RAW snímky na úrovni surových dat senzoru (0. AI Sensor Denoise), aplikujte optické korekce Lensfun, vyvolejte tóny pomocí Exposure a AgX Tone Mapping, dolaďte detaily přes lokální masky a vyexportujte barevně řízené sRGB JPEG nebo 16-bitové TIFF soubory.
5. **Tisk a rychlé prohlížení (PhotoPrint / PhotoView):** Vytiskněte bezokrajové či orámované fotografie (10×15 cm, 13×18 cm, A4) s kontrolou teoretického DPI nebo si hotovou složku prohlédněte v PhotoView.

---

## 2. PhotoSort — Rychlé třídění RAW+JPEG sérií

- **Automatické párování RAW + JPEG:** Soubory se stejným názvem (např. IMG_1234.CR3 + IMG_1234.JPG) se zobrazují jako jeden pár — hodnocení i smazání se projeví na obou souborech i na .xmp sidecaru současně.
- **Lupa 1:1 (Z / dvojklik LMB / prostřední tlačítko):** Ověřte ostrost oka při zvětšení 1,0× až 10,0×; lupa si pamatuje zvětšení i polohu výřezu při listování mezi snímky. Při zobrazení 1:1 Fit listujete šipkami Vlevo / Vpravo nebo Mezerníkem / BackSpace.
- **Chytré hodnocení a úklid (0–5, Del, Shift+Del):** Klávesami 1–5 nastavíte hvězdičky; klávesa 0 na nehodnoceném snímku nastaví 1★ a na hodnoceném ji vrátí na 0★. Klávesa Del smaže aktuální pár RAW+JPEG, zatímco Shift+Del hromadně smaže všechny nehodnocené (0★) páry ve složce.

---

## 3. PhotoLeader — Import, katalog, klíčová slova, mapa a prezentace

- **Průvodce importem a hromadné přejmenování:** Kopírování snímků z SD karty nebo složky do datovaných podsložek (RRRR-MM-DD_TEXT) s až 10 uloženými EXIF šablonami ({YYYY}, {MM}, {DD}, {HH}, {mm}, {ss}, {SEQ3}, {TEXT}, {ORIG}), převodem přípon na malá písmena a kontrolou duplicit v celém katalogu.
- **Mřížka knihovny a inspektor metadat:** Filtrování podle hvězdiček (1★+ až 5★), klíčových slov, neoznačených fotek (Untagged / No GPS) i EXIF údajů. Dvojklikem na miniaturu v mřížce nebo dvojklikem na pravý horní náhled v inspektoru otevřete Detail & Loupe.
- **Systémová schránka (Ctrl+C / Ctrl+X / Ctrl+V):** Zkopíruje nebo vyjmout označené položky (automaticky včetně spárovaných RAW + JPEG + .xmp) přímo do systémové schránky pro vložení ve Správci souborů (Nautilus).
- **Hierarchická klíčová slova a XMP synchronizace:** Víceúrovňové tagy (např. Fauna/Ptáci/Sýkora) a hodnocení (0–5★) se zapisují přímo do .xmp sidecarů i metadat JPEG.
- **Interaktivní GPS mapa (libshumate):** Přiřazení GPS polohy z mini-mapy v inspektoru nebo výběr oblasti na celoobrazovkové mapě OpenStreetMap (M).
- **Detail & Loupe a Prezentace (S / B):** V horní liště detailu zvolíte interval prezentace (1s / 2s / 3s / 5s / 8s), efekt Ken Burns (B) a režim celé obrazovky Fullscreen (F11) — ve Fullscreenu i při spuštěné prezentaci se pozadí kolem fotografie automaticky přepne na čistě černou (#000000).

---

## 4. PhotoLab — 32-bitový RAW a JPEG editor

### Lineární pipeline v 32-bitové přesnosti (OpenCL GPU + OpenMP)
1. **0. AI Sensor Denoise:** Neuronové odstranění šumu na úrovni surových dat senzoru pomocí profilů .onnx + .pdcal natrénovaných v PhotoDenoise. Funguje pro RAW soubory (Off, Export Only, Active in Preview); u JPEGů se automaticky přeskočí.
2. **1. Lens Correction (Lensfun):** Automatická korekce chromatické aberace (TCA), vinětace a zkreslení objektivu podle EXIF.
3. **2. Crop & 3. Rotate / Perspective:** Interaktivní ořez s předvolbami poměru stran (Free Aspect, 3:2 10×15, 4:3, 5:4 8×10, 7:5 13×18, √2:1 ISO A4/A5, 16:9, 1:1) včetně otočení na výšku/šířku (Flip), narovnání horizontu i perspektivy.
4. **4. White Balance:** Vyvážení bílé v lineárním prostoru (1400 K – 12000 K a Tint) s bodovým i plošným kapátkem.
5. **5. Exposure & Highlights:** Expozice v EV, prostorově vyhlazená komprese přepalů a prokreslení stínů bez haló artefaktů a černý bod (podporuje více vrstev přes +).
6. **6. AgX Tone Mapping & Vignette:** Filmová tonální křivka s přirozenou desaturací jasných světel a kreativní post-crop vinětací (**Vignette** -1,0 až +0,5) pro jemné ztmavení či zesvětlení rohů.
7. **7. Color Balance:** Živost (Vibrance), sytost a tónování stínů a světel (podporuje více vrstev přes +).
8. **8. Local Contrast:** Perceptuální kladný mikrokontrast pro čistou kresbu detailů bez vrstevnic v sytých tónech a plynulé záporné změkčení (-0,05 až -2,50) se zachováním hlavních kontur v celém rozsahu posuvníku (podporuje více vrstev přes +).
9. **9. Denoise & 10. Sharpen:** Dočištění jasového/barevného šumu a doostření hran bez zvýraznění šumu v pozadí (podporuje více vrstev přes +).

### Lokální masky a oko viditelnosti v hlavičce modulu
- Moduly **5–10** i každá přidaná vrstva (+) obsahují vlastní maskování: **Kruhový gradient (Elipsa)**, **Lineární gradient**, **Štětec**, **Parametrickou masku (Jz / hz)** a **Uzavřenou křivku (Path)**.
- Prostorovou masku lze kombinovat s rozsahem jasu (**Jz Min / Max / Feather**) a kruhovým voličem odstínu **360° Hue Ring** (tažením po kruhu volíte středový odstín, kolečkem myši šířku záběru).
- **Přepínač oka v hlavičce modulu:** Jakmile má modul nebo přidaná vrstva aktivní masku, objeví se přímo vedle jejího názvu v hlavičce **ikona oka**. Kliknutím na ni (i když je modul sbalený!) zobrazíte žluté překrytí masky a její úchyty na plátně (exkluzivní režim — vždy svítí nejvýše jedno oko).

### Uživatelské presety a Správce presetů
- **Uložení presetu (+):** Vyberte, které z 11 modulů se mají uložit, a ponechte zaškrtnutou volbu **Reset unchecked modules to default when applying** (při aplikaci presetu se nezaškrtnuté moduly vrátí do výchozího stavu, takže se nepřenáší starý ořez ani masky).
- **Správce presetů (⚙) a krok zpět Undo (↶ / Ctrl+Z):** Umožňuje jedním kliknutím **aktualizovat**, **přejmenovat** nebo **smazat** uložený preset a kdykoli se vrátit až o 25 kroků úprav zpět tlačítkem **Undo (↶)** vedle Reset All nebo klávesou **Ctrl+Z**.

---

## 5. PhotoDenoise — Neuronové AI odšumění a trénování profilů snímače

- **Akcelerace NVIDIA CUDA GPU a CPU:** Využívá izolované prostředí Pythonu (~/.local/share/photodenoise/venv) s ONNX Runtime nastavené na 2 kliknutí přes **Setup AI Env**.
- **Dělený náhled (Split Loupe):** Porovnejte zašuměný RAW s výsledkem AI odšumění při zvětšení 100 % – 400 % s posuvníky Denoise Strength (%) a Detail & Edge Preservation (%).
- **Kalibrace snímače a trénování vlastního modelu:** Vyfoťte 5× tmavé snímky (Dark Frames) pro každé ISO (1600–51200) + 5 rozmanitých scén (5× ISO 100 + 5× vysoké ISO), změřte charakteristiku šumu (.pdcal) a natrénujte vlastní neuronovou síť (.onnx) uloženou v ~/.config/photostudio/sensor_profiles/ a sdílenou s **PhotoLab**.
- **Dávkový export do 16-bit DNG (Ctrl+E):** Uloží vyčištěné lineární DNG soubory (*_denoised.dng) se zachováním všech EXIF/XMP metadat.

---

## 6. PhotoPrint — Tiskové studio a náhled tiskového archu

- **Výběr snímků (Select Photos):** Procházení složek (nebo odeslání z PhotoLeader), označování jednotlivých fotek (M / 0) nebo hromadně podle orientace (Landscape + Square / Portrait + Square) s živým výpočtem **Theoretical DPI** pro zvolený papír.
- **Detail & Loupe:** Dvojklikem na miniaturu otevřete 1:1 kontrolu ostrosti s lupou (Z) a detekcí přepalů (O); dvojklikem LMB nebo Esc se vrátíte zpět do výběru.
- **WYSIWYG Náhled tisku (1 fotografie na arch):** Nastavte formát papíru (**10 × 15 cm**, **13 × 18 cm**, **A4**), styl **Fill & Crop (Borderless 1:1)** nebo **Fit Entire Photo**, volitelné datum, EXIF a vodoznak, zkontrolujte archy v Print Preview (vyřazení archu přes Del / K) a vytiskněte přes **PRINT NOW (P)**.

---

## 7. PhotoView — Rychlý prohlížeč fotografií

- Okamžité otevírání jednotlivých snímků i celých složek (včetně náhledů z RAW souborů a vektorové grafiky SVG).
- Plynulé zoomování ke kurzoru, prezentace Slideshow (S) s volbou intervalu (1s / 2s / 3s / 5s / 8s) a pohybem Ken Burns (B), automatické čistě černé pozadí (#000000) ve Fullscreenu (F11) a prezentaci, kopírování do systémové schránky (Ctrl+C) a přímý tisk (Ctrl+P).
