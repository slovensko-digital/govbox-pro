---
title: "Prepojenie s účtami na FS"
description: "Ako prepojiť účet na Finančnej správe s GovBox PRO."
keywords: ["financna-sprava", "schránky", "administrácia", "pridanie prepojenia"]
---

# Prepojenie s účtami na Finančnej správe

Administrátor môže v aplikácii nastaviť prepojenie s účtami na Finančnej správe.

::: callout warning "Upozornenie"
Ak potrebujete pridať prepojenie pre viaceré účty na Finančnej správe, kontaktujte podporu na: **podpora@slovensko.digital**.
:::

## Postup prepojenia účtu na Finančnej správe s GovBox PRO

1. **Otvorte Nastavenia**
   Administrátor klikne v ľavom bočnom menu na **"Nastavenia"**

2. **Prejdite do sekcie Administrácia**
   V sekcii **"Administrácia"**, klikne na možnosť **"API Prepojenia"**

3. **Kliknite na úpravu pripraveného API prepojenie**
   Administrátor klikne na tlačidlo s ikonou ceruzky vpravo pri pripravenom prepojení na Finančnú správu

4. **Vyplňte údaje o účte na Finančnej správe**
   Administrátor vyplní údaje pre prepojenie s účtom Finančnej správy:
   - **Názov** prepojenia - volitelné pole, ktoré slúži pre lepšiu orientáciu v nastaveniach
   - **Prihlasovacie meno na portál FS** - identifikátor, ktorým sa prihlasujete na portál Finančnej správy
   - **Heslo na portál FS** - heslo, ktorým sa prihlasujete na portál Finančnej správy 
   
   Administrátor klikne na tlačidlo **"Uložiť"**

5. **Načítajte oprávnenie na zastupovanie z účtu na Finančnej správe**
   Administrátor klikne na tlačidlo **"Automaticky vytvoriť schránky"** pri danom prepojení na Finančnú správu. Týmto sa načítajú schránky, na ktoré má účet oprávnenie na zastupovanie

::: callout warning "Upozornenie"
Ak by ste na portáli Finančnej správy zmenili heslo k svojmu účtu, je potrebné aktualizovať aj heslo uložené v GovBox PRO.
:::

## Keď prihlásenie na Finančnú správu zlyhá

Ak Finančná správa odmietne uložené prihlasovacie údaje, napríklad po zmene hesla na portáli, GovBox PRO zobrazí upozornenie v zozname správ všetkým používateľom organizácie.

Administrátor v upozornení klikne na názov prepojenia, zadá nové heslo a klikne na **"Uložiť"**. GovBox PRO sa hneď prihlási na Finančnú správu a keď prihlásenie prejde, upozornenie zmizne.

![Upozornenie pre administrátora](../../assets/images/fs/login-failed-admin.png)

Ostatní používatelia vidia výzvu, aby kontaktovali administrátora.

![Upozornenie pre ostatných používateľov](../../assets/images/fs/login-failed-user.png)
