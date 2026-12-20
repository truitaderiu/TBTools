# TBTools

Alternativa nativa, lleugera i modular a Pock per a la Touch Bar del Mac, escrita 100% en Swift + AppKit + SwiftUI sense dependències externes.

## Què inclou

- **Conserva els 4 controls de la dreta de macOS** (brillantor, volum, captura de pantalla i mostrar escriptori).
- **Sense icona a la barra de menús:** corre silenciosament en segon pla; obre **TBTools** des de Spotlight, Raycast o `/Applications/TBTools.app` per obrir la finestra dedicada de configuració (en tancar-la desapareix del Dock).
- **Creu `×` minúscula i sense fons** situada just a la dreta de les apps obertes (o amagada del tot).
- **11 widgets modulars** (els widgets desactivats aturen els seus temporitzadors i observadors):
  - **Apps obertes:** icones amb indicador d'app activa, clic per activar/amagar i pulsació llarga (`0,45 s`) per obrir una finestra nova (`⌘N`).
  - **Rellotge i zona horària:** `HH:mm:ss` amb xifres tabulars, etiqueta de zona horària + indicador `DST on/off`, i desplegable amb rellotge mundial.
  - **Temps / Clima:** impulsat pel motor multimodel de [Temps](https://github.com/truitaderiu/Temps) (`AROME HD` 1,5 km, `ICON-EU`, `ECMWF IFS` via Open-Meteo + telemetria en directe **XEMA** del Meteocat a Catalunya), amb llista d'ubicacions desades i botó per alternar entre previsió horària i selector d'ubicacions.
  - **Bateria:** percentatge i estat de càrrega; dins el desplegable llegeix els sensors reals d'**AppleSMC** (`PSTR`, `PDTR`, `B0AV`, `B0AC`) per mostrar els watts que entren o surten (`+W`/`-W`), el consum instantani del sistema i l'entrada del carregador en temps real.
  - **Data / Calendari:** format català i tira horitzontal desplaçable de `±30` dies amb el vermell d'Apple Calendar (`#FF3B30`).
  - **Wi-Fi / Xarxa:** només la icona a la barra principal; dins el desplegable mostra el nom real de la xarxa (SSID), IPv4 local, velocitat `↓/↑` i senyal (`dBm`).
  - **CPU i RAM**, **Multimèdia**, **Volum i brillantor**, **Controls ràpids** (Cafeïna, Bloquejar, Captura, Touch Bar nativa) i **Pomodoro / Temporitzador** (presets ràpids en mantenir premut).
- **Drecera global:** `⌃ ⌥ ⌘ T` per alternar entre TBTools i la Touch Bar nativa en qualsevol moment.
- **Signatura estable per Bundle ID** (`designated => identifier "com.sage.tbtools"`) perquè macOS no perdi el permís d'Accessibilitat en recompilar.

## Instal·lació ràpida

Requisits: macOS 13+ (provat en Apple Silicon) i les Command Line Tools de Swift (`xcode-select --install`).

```bash
git clone https://github.com/truitaderiu/TBTools.git
cd TBTools
./scripts/build-app.sh --install --run
```

## Permisos opcionals i configuració

- **Ubicació (Localització):** opcional; permet mostrar el nom real (SSID) del Wi-Fi i detectar la ubicació automàtica del widget de Temps.
- **Accessibilitat:** opcional; permet enviar `⌘N` per obrir una finestra nova quan mantens premuda la icona d'una app a la Touch Bar.
- La configuració es desa en temps real a `~/Library/Application Support/TBTools/config.json`.
