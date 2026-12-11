// O CRONÔMETRO DA SÚMULA (vindo do Rivvals): o apito, a vibração e a tela acesa.
// Quem chama é o Componentes/CronometroDaSumula.razor (import como módulo).
//
// destravar() → no toque em "Começar" ou "Continuar". O iPhone (e o Chrome) só deixa tocar som depois de um
//   toque da pessoa: aqui o som é destravado para o apito do fim poder tocar sozinho depois.
// apito() → dois apitos curtos e um longo, mais a vibração no Android. O som é feito na hora (Web Audio),
//   sem arquivo para baixar.
// telaAcesa(true|false) → não deixa a tela apagar enquanto o relógio corre (Wake Lock). Com a tela apagada o
//   navegador para a página e o apito não toca; o tempo continua certo (vem da hora guardada no banco).

let contexto = null;
let trava = null;
let querTelaAcesa = false;

function audio() {
    if (!contexto) {
        const Classe = window.AudioContext || window.webkitAudioContext;
        if (!Classe) return null;
        contexto = new Classe();
    }
    if (contexto.state === 'suspended') contexto.resume();
    return contexto;
}

export function destravar() {
    const c = audio();
    if (!c) return;
    const o = c.createOscillator();
    const g = c.createGain();
    g.gain.value = 0;
    o.connect(g);
    g.connect(c.destination);
    o.start();
    o.stop(c.currentTime + 0.01);
}

// Um apito: frequência de apito de juiz, com o volume subindo e descendo rápido (sem estalo).
function toque(c, inicio, duracao) {
    const o = c.createOscillator();
    const g = c.createGain();
    o.type = 'square';
    o.frequency.value = 2600;
    g.gain.setValueAtTime(0.0001, inicio);
    g.gain.exponentialRampToValueAtTime(0.25, inicio + 0.02);
    g.gain.setValueAtTime(0.25, inicio + duracao - 0.04);
    g.gain.exponentialRampToValueAtTime(0.0001, inicio + duracao);
    o.connect(g);
    g.connect(c.destination);
    o.start(inicio);
    o.stop(inicio + duracao + 0.02);
}

export function apito() {
    const c = audio();
    if (c) {
        const t = c.currentTime + 0.05;
        toque(c, t, 0.18);
        toque(c, t + 0.3, 0.18);
        toque(c, t + 0.6, 0.9);
    }
    if (navigator.vibrate) navigator.vibrate([200, 100, 200, 100, 800]);
}

async function pedirTrava() {
    if (!querTelaAcesa || trava || !('wakeLock' in navigator) || document.visibilityState !== 'visible') return;
    try {
        trava = await navigator.wakeLock.request('screen');
        trava.addEventListener('release', () => { trava = null; });
    } catch {
        trava = null;   // bateria fraca, navegador antigo: segue sem
    }
}

export function telaAcesa(ligar) {
    querTelaAcesa = !!ligar;
    if (querTelaAcesa) {
        pedirTrava();
    } else if (trava) {
        trava.release();
        trava = null;
    }
}

// Voltou para o app: a trava caiu quando saiu; pede de novo.
document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') pedirTrava();
});
