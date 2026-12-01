# GovBox Pro

GovBox Pro je webová aplikácia, ktorá slúži na organizáciu práce so správami zo schránok na slovensko.sk. Je intuitívna, responzívna a dôrazom na silnú konfigurovateľnosť podľa potrieb používateľov.

GovBox pro je zameraný primárne na používateľov, ktorí majú väčšie množstvo agendy so štátom alebo chcú v roku 2024 so štátnou schránkou pracovať v modernom rozhraní a z mobilných zariadení.

![Screenshot](docs/govbox-pro-screenshot2.png?raw=true)

**Medzi klúčové funkcionality (na rozdiel od štátnych schránok) patrí:**
- Zobrazovanie správ vo vláknach a odfiltrovanie nepodstatných technických správ.
- Okamžité prepínanie medzi viacerými schránkami alebo zobrazenie správ naprieč rôznymi schránkami naraz.
- Riadenie workflowu a prístupu k správam pre rôzne skupiny používateľov.
- Podpora pre automatizáciu, hromadné spracovanie, elektronické podpisovanie (cez [Autogram](https://github.com/slovensko-digital/autogram)) a podávanie podaní.
- Dlhodobá archivácia elektronicky podpísaných dokumentov.
- Responzívny dizajn pre mobilné zariadenia, natívne notifikácie, PWA.
- Pripravené pre SaaS, aj on-premise nasadenie.
- Open API pre integráciu s inými systémami.
- Kompletne open-source.

## Autori a sponzori

Autorom tohto projektu je Solver IT, s.r.o. v spolupráci so občianskym združením Slovensko.Digital, ďaľší rozvoj a prevádzku v SaaS režime zabezpečujú Služby Slovensko.Digital, s.r.o.

*Tento projekt je spolufinancovaný z prostriedkov Európskeho fondu regionálneho rozvoja v rámci Operačného programu Integrovaná infraštruktúra. **GovBox Pro/NFP311070CTK1**.*

## Vývoj

Komunitný vývoj prebieha na GitHube, detaily k rozbehaniu prostredia je môžné nájsť v [DEVELOPER.md](DEVELOPER.md). 

Ak sa chcete zapojiť, ozvi sa nám [na komunitnom Slack](https://slack.slovensko.digital/)-u.

### Externé závislosti

- Sťahovanie správ vyžaduje integráciu na slovensko.sk (ÚPVS) a napojenie cez komponent [slovensko.sk API](https://github.com/slovensko-digital/slovensko-sk-api) alebo  cez službu [GovBox API](https://ekosystem.slovensko.digital/sluzby/govbox-api).
- Na podpisovanie sa využíva [Autogram](https://sluzby.slovensko.digital/autogram).
- Dlhodobá archivácia vyžaduje komponent [govbox-pro-archiver](https://github.com/slovensko-digital/govbox-pro-archiver).
- Podania na finančnú správu vyžadujú komponent [FS API](https://github.com/slovensko-digital/fs-api).

### Sieťová komunikácia

Pri on-premise nasadení s obmedzeným prístupom na internet (proxy, firewall) treba povoliť nasledujúce spojenia. Všetky sú HTTPS na port 443.

Server GovBox Pro volá:

| Cieľ | Kedy |
|---|---|
| `FS_API_URL` | Podania na finančnú správu. FS API potrebuje vlastný prístup na servery finančnej správy, pozri [jeho README](https://github.com/slovensko-digital/fs-api#outbound-network-access). |
| `FS_FORMS_STORAGE_API_URL`, napr. `https://forms-slovensko-digital.s3.eu-central-1.amazonaws.com/fs` | Formuláre finančnej správy: sťahovanie XSD a XSLT (`AUTO_SYNC_FS_FORMS=ON`) a obrázky formulárov pri tvorbe PDF. |
| `GB_API_URL` | Schránky na slovensko.sk (ÚPVS) cez GovBox API alebo slovensko.sk API. |
| `UPVS_FORMS_STORAGE_API_URL` | Formuláre ÚPVS (`AUTO_SYNC_UPVS_FORMS=ON`). |
| `ARCHIVER_API_URL` | Dlhodobá archivácia. |
| `oauth2.googleapis.com`, `www.googleapis.com` | Prihlasovanie cez Google (`GOOGLE_CLIENT_ID`). |
| `login.microsoftonline.com`, `graph.microsoft.com` | Prihlasovanie cez Microsoft (`AZURE_APPLICATION_CLIENT_ID`). |
| `api.rollbar.com` | Hlásenie chýb (`ROLLBAR_ACCESS_TOKEN`). |
| `uptime.betterstack.com` | Heartbeat synchronizácie schránok (`BETTER_UPTIME_TOKEN_*`). |
| Adresy webhookov | Webhooky v automatizačných pravidlách. |

Prihlasovanie menom a heslom (`IDENTITY_AUTH=true`) ani ÚPVS SSO server von nevolá. E-maily GovBox Pro neposiela. Služby, ktorých premenné nie sú nastavené, sa nevolajú.

Prehliadače používateľov okrem samotného GovBoxu potrebujú:

- `https://loopback.autogram.slovensko.digital:37200` a `http://localhost:37200` na podpisovanie cez Autogram. Doména sa vo verejnom DNS prekladá na `127.0.0.1`, takže ju DNS musí vedieť preložiť a proxy ju nesmie zachytávať.
- `FS_FORMS_STORAGE_API_URL` pre štýly a obrázky vo vizualizáciách formulárov finančnej správy.
- Prihlasovacie stránky Googlu (`accounts.google.com`), Microsoftu (`login.microsoftonline.com`) alebo ÚPVS (`prihlasenie.slovensko.sk`), ak sa používajú.

HTTP klienti GovBoxu berú proxy z premenných `https_proxy`, `http_proxy` a `no_proxy`. Do `no_proxy` patria interné adresy, napríklad databáza a FS API.

## Licencia

Tento softvér je licencovaný pod [licenciou EUPL v1.2](LICENSE).

V skratke to znamená, že tento softvér môžete voľne používať komerčne aj nekomerčne, môžete vytvárať vlastné verzie a to všetko za predpokladu, že prípadné vlastné zmeny a rozšírenia tiež zverejníte pod rovnakou licenciou a zachováte originálny copyright pôvodných autorov. Softvér sa poskytuje "ber ako je", bez záväzkov.

Tento projekt je postavený na open-source softvéri, ktorý umožnuje jeho používanie tiež komerčne, aj nekomerčne.

