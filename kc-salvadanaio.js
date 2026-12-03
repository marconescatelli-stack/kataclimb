/* KC-BUILD: kc-salvadanaio v1 · 2026-12-03 · SALVADANAIO REGALO (consegna Salvadanaio regalo v1, parte C;
 * stripe-worker v3.106, DB Salvadanaio_passo1). Pezzi comuni alle pagine dove si prenota e si paga
 * (inizia.html, inizia-giovani.html, inizia-minori.html): riconoscere un codice di salvadanaio (KS-…),
 * controllarlo con POST /salvadanaio-verifica, calcolare quanto paga il salvadanaio e quanto la carta,
 * le frasi da mostrare.
 *
 * La parola è sempre "salvadanaio", MAI "crediti" (nel portale i crediti sono i soldi che l'allievo deve).
 *
 * Il conto qui è SOLO per mostrare la riga prima del pagamento: decide il Worker (applicaSalvadanaio),
 * con la stessa regola: si usa min(saldo, totale); se alla carta resterebbero da 1 a 49 centesimi,
 * il salvadanaio paga un po' meno e la carta paga 0,50 € (sotto Stripe non accetta la carta).
 *
 * ⚠ CACHE — sw.js serve i .js cache-first: il tag va scritto con ?v= e il numero va ALZATO a ogni
 * modifica di questo file. Versione query in uso: v=1.
 * ⚠ TENUTA — le pagine lo usano dietro `if (window.kcSalvadanaio)`: senza questo file un codice KS
 * passa per il controllo del buono e riceve la frase "codice non risulta", la pagina non si rompe.
 */
(function (global) {
  'use strict';

  var MINIMO_CARTA_CENT = 50;

  function pulisci(codice) {
    return String(codice == null ? '' : codice).toUpperCase().replace(/\s+/g, '');
  }
  // KS-XXXX-XXXX = salvadanaio; KC-… = buono regalo (resta su /buono-verifica)
  function eCodice(codice) {
    return /^KS/.test(pulisci(codice));
  }

  // 20 → "20 €", 24.5 → "24,50 €"
  function euroDaCent(cent) {
    cent = Math.round(Number(cent) || 0);
    var e = Math.floor(cent / 100), c = cent % 100;
    return (c ? e + ',' + (c < 10 ? '0' : '') + c : String(e)) + ' €';
  }
  function euro(eur) { return euroDaCent(Math.round((Number(eur) || 0) * 100)); }

  // { usaCent, cartaCent } per un saldo e un totale in euro
  function quota(saldoEur, totaleEur) {
    var saldo = Math.max(0, Math.round((Number(saldoEur) || 0) * 100));
    var tot = Math.max(0, Math.round((Number(totaleEur) || 0) * 100));
    var usa = Math.min(saldo, tot);
    var resto = tot - usa;
    if (resto > 0 && resto < MINIMO_CARTA_CENT) usa = tot - MINIMO_CARTA_CENT;
    if (usa < 0) usa = 0;
    return { usaCent: usa, cartaCent: tot - usa };
  }

  // "Dal salvadanaio di Anna: −20 €. Paghi con la carta: 5 €" / "… Paghi 0 €: copre tutto il salvadanaio"
  function riga(nome, q) {
    var di = nome ? 'Dal salvadanaio di ' + nome : 'Dal salvadanaio';
    if (!q || q.usaCent <= 0) return '';
    return di + ': −' + euroDaCent(q.usaCent) + '. ' +
      (q.cartaCent > 0 ? 'Paghi con la carta: ' + euroDaCent(q.cartaCent) : 'Paghi 0 €: copre tutto il salvadanaio');
  }

  // testo del bottone di pagamento
  function bottone(q, totaleEur) {
    if (!q || q.usaCent <= 0) return null;
    return q.cartaCent > 0 ? 'Paga e prenota · ' + euroDaCent(q.cartaCent) : 'Prenota · 0 € con il salvadanaio';
  }

  // fascia in alto quando il salvadanaio è attivo
  function fascia(nome, saldoEur) {
    return '🐷 Salvadanaio di ' + (nome || '') + ' · ' + euro(saldoEur) + ' disponibili';
  }

  // POST /salvadanaio-verifica { codice } → { ok, nome, saldo } | { ok:false, motivo }
  function verifica(workerUrl, codice) {
    return fetch(workerUrl + '/salvadanaio-verifica', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ codice: pulisci(codice) })
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (d) {
        if (!r.ok && !d.motivo) d.motivo = 'errore';
        return d || {};
      });
    });
  }

  // frase per un codice di salvadanaio che non va
  function avvisoVerifica(r) {
    var m = r && r.motivo;
    if (r && r.ok === true && !(Number(r.saldo) > 0)) {
      return { whatsapp: false, testo: 'Il salvadanaio di ' + (r.nome || 'questa persona') + ' adesso è vuoto. Puoi prenotare pagando con la carta.' };
    }
    if (m === 'codice_non_valido' || m === 'non_trovato') {
      return { whatsapp: true, testo: 'Questo codice non risulta. Controlla di averlo scritto come nella mail del regalo, per esempio KS-7HQM-2XRD. Se è giusto, scrivici su WhatsApp.' };
    }
    return { whatsapp: true, testo: 'Non riusciamo a controllare il salvadanaio in questo momento. Riprova tra un minuto o scrivici su WhatsApp.' };
  }

  // la risposta del checkout dice che il salvadanaio NON è stato usato: perché, in una frase
  function testoNonUsato(motivo, nome) {
    var di = nome ? 'Il salvadanaio di ' + nome : 'Il salvadanaio';
    switch (motivo) {
      case 'saldo_insufficiente':
      case 'saldo_zero':
        return di + ' nel frattempo è cambiato e adesso non basta. Puoi pagare tutto con la carta, oppure chiudere e scriverci su WhatsApp.';
      case 'importo_troppo_piccolo':
        return di + ' ha troppo poco per questo pagamento. Puoi pagare tutto con la carta.';
      default:
        return di + ' non si è potuto usare in questo momento. Puoi pagare tutto con la carta, oppure chiudere e riprovare tra un minuto.';
    }
  }

  global.kcSalvadanaio = {
    pulisci: pulisci, eCodice: eCodice, euro: euro, euroDaCent: euroDaCent,
    quota: quota, riga: riga, bottone: bottone, fascia: fascia,
    verifica: verifica, avvisoVerifica: avvisoVerifica, testoNonUsato: testoNonUsato
  };
})(window);
