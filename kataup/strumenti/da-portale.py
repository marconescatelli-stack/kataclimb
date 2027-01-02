#!/usr/bin/env python3
"""Genera l'applicazione KataUp a sé partendo dalla pagina dei Rituali del portale KataClimb.

Uso (dalla cartella che contiene sia il repo kataclimb sia questa cartella kataup):
    python3 kataup/strumenti/da-portale.py <cartella del repo kataclimb> <cartella kataup>

La pagina del portale (mobilita-bacino-anche.html) resta la sorgente: esercizi, figure, voce, lingue.
Qui si cambia solo quello che lega la pagina al portale: nome, icona, link, testi che dicono "portale".
Ogni sostituzione deve trovare il suo testo esattamente una volta: se la pagina del portale cambia
in quel punto lo script si ferma e dice quale, così non esce un'applicazione a metà.
"""
import json, re, shutil, sys, os

SRC = sys.argv[1] if len(sys.argv) > 1 else '.'
OUT = sys.argv[2] if len(sys.argv) > 2 else 'kataup'

h = open(os.path.join(SRC, 'mobilita-bacino-anche.html'), encoding='utf-8').read()

def rep(old, new, n=1):
    global h
    c = h.count(old)
    if c != n:
        sys.exit('FERMO: attese %d occorrenze, trovate %d, per: %s' % (n, c, old[:90]))
    h = h.replace(old, new)

# nome, icona, manifest
rep('<title>Rituali a corpo libero</title>', '<title>KataUp</title>')
rep('<link rel="apple-touch-icon" href="mobilita-icon-180.png">', '<link rel="apple-touch-icon" href="icon-180.png">')
rep('<link rel="manifest" href="mobilita.webmanifest">', '<link rel="manifest" href="manifest.webmanifest">')
rep('<h1 id="gateh">Rituali a corpo libero</h1>', '<h1 id="gateh">KataUp</h1>')
rep('document.getElementById("gateh").textContent="Rituali a corpo libero · parte superiore"', 'document.getElementById("gateh").textContent="KataUp · parte superiore"')
rep('    <h1>Rituali a corpo libero</h1>', '    <h1>KataUp</h1>\n    <p class="et" style="margin:2px 0 0">Rituali a corpo libero</p>')

# niente ritorno al portale: al suo posto il nome
rep('<a class="back" href="portale.html">&#8249; Torna al portale</a>', '<span class="back" style="font-weight:800;letter-spacing:.02em">KataUp</span>')

# accesso: per ora valgono email e password dell'account KataClimb
rep('<p id="gatehint" hidden>Entri con Google o hai dimenticato la password? <a href="portale.html">Entra dal portale</a>, poi torna su questa pagina: ti riconosce da sola.</p>',
    '<p id="gatehint" hidden>Hai dimenticato la password? <a href="https://kataclimb.com/imposta-password.html">Impostane una nuova</a>, poi torna qui.</p>')
rep('"Questa pagina è per chi è nel portale KataClimb. Entra con il tuo account."', '"Entra con la tua email e la tua password."')
rep('"Non riesco a collegarmi al portale adesso. Riprova tra poco."', '"Non riesco a collegarmi adesso. Riprova tra poco."', 2)

# testi che nominano il portale
rep('La prima volta ti chiede email e password del portale, poi ti riconosce.', 'La prima volta ti chiede email e password, poi ti riconosce.')
rep('Il diario si salva nel tuo profilo del portale.', 'Il diario si salva nel tuo profilo.')
rep('Restano nel tuo profilo del portale: le vedete solo tu e Marco', 'Restano nel tuo profilo: le vedete solo tu e Marco')
rep('Il portale lo sviluppiamo insieme. Scrivici', 'KataUp lo sviluppiamo insieme. Scrivici')

# aperta dalla sua icona: il riquadro "mettila sulla Home" non serve più, in nessun caso
a = h.index('try{ if(navigator.standalone||matchMedia("(display-mode: standalone)").matches){')
b = h.index('} }catch(e){}', a) + len('} }catch(e){}')
h = h[:a] + 'try{ if(navigator.standalone||matchMedia("(display-mode: standalone)").matches)$("homebox").hidden=true; }catch(e){}' + h[b:]

# segno di versione
h = h.replace('<head>', '<head>\n<!-- KataUp · applicazione a sé, generata da kataclimb/mobilita-bacino-anche.html con strumenti/da-portale.py. Non modificare a mano: si cambia la pagina del portale e si rigenera. -->', 1)

os.makedirs(OUT, exist_ok=True)
open(os.path.join(OUT, 'index.html'), 'w', encoding='utf-8').write(h)

# dizionario spagnolo: lo stesso del portale, più le frasi cambiate qui sopra
s = open(os.path.join(SRC, 'rituali-es.js'), encoding='utf-8').read()
i = s.index('\nd:') + 3; j = s.index(',\ngiorni:')
d = json.loads(s[i:j])
d.update({
 'KataUp': 'KataUp',
 'KataUp · parte superiore': 'KataUp · parte superior',
 'Entra con la tua email e la tua password.': 'Entra con tu correo y tu contraseña.',
 'Non riesco a collegarmi adesso. Riprova tra poco.': 'No consigo conectarme ahora. Inténtalo dentro de un momento.',
 'Hai dimenticato la password?': '¿Has olvidado la contraseña?',
 'Impostane una nuova': 'Crea una nueva',
 ', poi torna qui.': ', y después vuelve aquí.',
 'Sulla Home compare l\'icona con l\'omino. La prima volta ti chiede email e password, poi ti riconosce.': 'En la pantalla de inicio aparece el icono con el muñeco. La primera vez te pide el correo y la contraseña, después te reconoce.',
 'La sessione si segna da sola quando arrivi in fondo alla sequenza. Il diario si salva nel tuo profilo.': 'La sesión se apunta sola cuando llegas al final de la secuencia. El diario se guarda en tu perfil.',
 'È una tua scelta, come per i video dei Kata. Restano nel tuo profilo: le vedete solo tu e Marco, che sta studiando questo percorso. Puoi toglierle quando vuoi.': 'Es una decisión tuya, como con los vídeos de los Kata. Se quedan en tu perfil: las veis solo tú y Marco, que está estudiando este recorrido. Puedes quitarlas cuando quieras.',
 'KataUp lo sviluppiamo insieme. Scrivici un\'idea, una cosa che non trovi o una cosa che non capisci.': 'KataUp lo desarrollamos juntos. Escríbenos una idea, algo que no encuentras o algo que no entiendes.',
})
open(os.path.join(OUT, 'rituali-es.js'), 'w', encoding='utf-8').write(s[:i] + json.dumps(d, ensure_ascii=False, indent=0) + s[j:])

# icone e manifest
for a_, b_ in (('mobilita-icon-180.png', 'icon-180.png'), ('mobilita-icon-192.png', 'icon-192.png'), ('mobilita-icon-512.png', 'icon-512.png'), ('favicon.ico', 'favicon.ico')):
    shutil.copyfile(os.path.join(SRC, a_), os.path.join(OUT, b_))
json.dump({"name": "KataUp", "short_name": "KataUp", "start_url": "./?app=1", "scope": "./", "display": "standalone",
           "background_color": "#1b1c1f", "theme_color": "#1b1c1f",
           "icons": [{"src": "icon-192.png", "sizes": "192x192", "type": "image/png"}, {"src": "icon-512.png", "sizes": "512x512", "type": "image/png"}]},
          open(os.path.join(OUT, 'manifest.webmanifest'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print('KataUp generata in', OUT, '·', len(h), 'byte · frasi in spagnolo:', len(d))
