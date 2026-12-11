// =====================================================================
// O CARTÃO PARA COMPARTILHAR NO WHATSAPP (trazido do Rivvals, 11/12/2026).
// Adaptado para o AFC Cartola: as cores ficam aqui mesmo (PALETA, abaixo,
// as do Rivvals), a marca é a do app, os escudos podem ser uma imagem
// (img/time-vermelho.png) e as silhuetas são as do AFC Cartola (a escolhida,
// com as cores dela, ou o desenho da posição, um caminho SVG 100 x 100).
//
// Texto original do Rivvals:
//
// Desenha uma imagem 1080 x 1350 (o tamanho que o WhatsApp e o Instagram
// mostram inteiro) com os TIMES sorteados, o RESULTADO de um jogo ou o
// RANKING da Panela, nas cores e fontes do app. Os dados vêm prontos do
// C# (Services/CartaoCompartilhado.cs); aqui é só desenho.
//
// O visual (refeito em 27/11/2026, pedido do Eduardo): o estádio do app
// no fundo, o logo no topo e painéis de vidro escuro por cima, como uma
// transmissão de TV. Os destaques usam os desenhos dos lances
// (img/lances/<chave>.webp) pintados na cor do lance, como na súmula.
//
// Dois passos, de propósito (componente BotaoCompartilhar):
//   1. preparar(cartao): desenha e devolve um link da imagem (a prévia);
//   2. enviar(): abre o "compartilhar" do celular com a imagem pronta.
// O celular (principalmente o iPhone) só deixa abrir o compartilhar logo
// depois de um toque. Desenhar demora um pouco; por isso o desenho vem
// antes, e o toque em "Enviar" abre o compartilhar na hora.
// Sem o compartilhar (computador): a imagem é baixada.
//
// As cores vêm das variáveis do CSS (variaveis.css): um lugar só.
// =====================================================================

const L = 1080, A = 1350, M = 64;    // largura, altura, margem
const TOPO_CORPO = 350, FIM_CORPO = 1236;

const MARCA = 'AFC CARTOLA', LOGO = 'icons/icon-192.png';

let pronto = null;   // { arquivo, texto, blob, url } do último cartão preparado

// As cores do desenho (as do Rivvals, que o AFC Cartola não tem no CSS).
const PALETA = {
    '--rv-fundo': '#07110D',
    '--rv-destaque': '#19C98A',
    '--rv-texto': '#E8EFEB',
    '--rv-texto-suave': '#8FA39A',
    '--rv-positivo': '#1FE3A0',
    '--rv-positivo-fundo': '#0B3D2E',
    '--rv-negativo': '#E5484D',
    '--rv-atencao': '#F5C518',
    '--rv-cartao-vidro': 'rgba(10, 22, 17, 0.78)',
    '--rv-cartao-linha': 'rgba(232, 239, 235, 0.14)',
    '--rv-cartao-prata': '#C9D4CE',
    '--rv-cartao-bronze': '#C98A4B',
    '--rv-campo-grama': '#1C7A45',
    '--rv-campo-grama-escura': '#176A3B',
    '--rv-campo-linha': '#FFFFFF',
    '--rv-campo-sombra': 'rgba(0, 0, 0, 0.45)',
    '--rv-campo-etiqueta-forte': 'rgba(0, 0, 0, 0.35)',
    '--rv-etiqueta-fundo': '#FFFFFF',
    '--rv-etiqueta-texto': '#0B0D0F',
    '--rv-etiqueta-positivo': '#0E9F6E',
    '--rv-etiqueta-negativo': '#D23B41',
    '--rv-silhueta-cor': '#3EE0A1',
    '--rv-silhueta-fundo': '#0F3D2C',
    '--rv-avatar-1': '#1F5FAE', '--rv-avatar-2': '#B3172A', '--rv-avatar-3': '#0B6B3A',
    '--rv-avatar-4': '#6B3FA0', '--rv-avatar-5': '#A3620B',
    '--rv-lance-gol': '#1FE3A0', '--rv-lance-assistencia': '#70B8FF', '--rv-lance-defesa': '#F5C518',
    '--rv-lance-desarme': '#FF9A3C', '--rv-lance-cartao': '#F5C518', '--rv-lance-vermelho': '#E5484D',
    '--time-vermelho': '#E5484D', '--time-amarelo': '#F5C518',
};
const cor = nome => PALETA[nome] ?? getComputedStyle(document.documentElement).getPropertyValue(nome).trim();
// Uma cor que pode vir como hex ou como nome de variável ("--rv-lance-gol").
const tinta = valor => (valor && valor.startsWith('--')) ? cor(valor) : valor;

export async function preparar(cartao) {
    await carregarFontes();
    const tela = document.createElement('canvas');
    tela.width = L;
    tela.height = A;
    const c = tela.getContext('2d');

    await fundo(c);
    await cabecalho(c, cartao);

    if (cartao.tipo === 'times') await corpoTimes(c, cartao);
    else if (cartao.tipo === 'resultado') await corpoResultado(c, cartao);
    else if (cartao.tipo === 'premios') await corpoPremios(c, cartao);
    else if (cartao.tipo === 'escalacao') await corpoEscalacao(c, cartao);
    else await corpoRanking(c, cartao);

    await rodape(c);

    const blob = await new Promise(ok => tela.toBlob(ok, 'image/png'));
    if (pronto?.url) URL.revokeObjectURL(pronto.url);
    pronto = { arquivo: cartao.arquivo, texto: cartao.texto, blob, url: URL.createObjectURL(blob) };
    return pronto.url;
}

// Devolve "compartilhado", "cancelado" ou "baixado".
export async function enviar() {
    if (!pronto) return 'cancelado';
    const arquivo = new File([pronto.blob], pronto.arquivo, { type: 'image/png' });
    if (navigator.canShare && navigator.canShare({ files: [arquivo] })) {
        try {
            await navigator.share({ files: [arquivo], text: pronto.texto });
            return 'compartilhado';
        } catch (erro) {
            if (erro && erro.name === 'AbortError') return 'cancelado';
            // Outro erro: cai no baixar.
        }
    }
    const a = document.createElement('a');
    a.href = pronto.url;
    a.download = pronto.arquivo;
    document.body.appendChild(a);
    a.click();
    a.remove();
    return 'baixado';
}

export function descartar() {
    if (pronto?.url) URL.revokeObjectURL(pronto.url);
    pronto = null;
}

// ---------------- Peças comuns ----------------

async function carregarFontes() {
    await Promise.all([
        document.fonts.load('700 96px "Barlow Condensed"'),
        document.fonts.load('600 40px "Barlow Condensed"'),
        document.fonts.load('700 40px "Barlow"'),
        document.fonts.load('600 40px "Barlow"'),
        document.fonts.load('500 40px "Barlow"'),
    ]);
}

// Imagens (o estádio, o logo, os desenhos dos lances, os escudos), uma vez só.
// Fotos de outro endereço (o storage): pede com "anonymous" para a imagem
// poder ir para o PNG; se o servidor não deixar, a foto fica de fora.
const imagens = new Map();
function imagem(src) {
    if (!src) return Promise.resolve(null);
    if (!imagens.has(src)) {
        imagens.set(src, new Promise(ok => {
            const img = new Image();
            if (/^https?:/.test(src)) img.crossOrigin = 'anonymous';
            img.onload = () => ok(img);
            img.onerror = () => ok(null);
            img.src = src;
        }));
    }
    return imagens.get(src);
}

// O estádio do app (o mesmo fundo das telas), escurecendo para baixo para o
// texto ler bem, e uma faixa verde no alto.
async function fundo(c) {
    c.fillStyle = cor('--rv-fundo');
    c.fillRect(0, 0, L, A);
    const estadio = await imagem('img/fundo-estadio.jpg');
    if (estadio) {
        const escala = Math.max(L / estadio.width, A / estadio.height);
        const w = estadio.width * escala, h = estadio.height * escala;
        c.drawImage(estadio, (L - w) / 2, (A - h) / 2, w, h);
    }
    const veu = c.createLinearGradient(0, 0, 0, A);
    const base = cor('--rv-fundo');
    veu.addColorStop(0, hexComAlfa(base, 0.35));
    veu.addColorStop(0.28, hexComAlfa(base, 0.7));
    veu.addColorStop(0.55, hexComAlfa(base, 0.88));
    veu.addColorStop(1, hexComAlfa(base, 0.96));
    c.fillStyle = veu;
    c.fillRect(0, 0, L, A);

    const faixa = c.createLinearGradient(0, 0, L, 0);
    faixa.addColorStop(0, cor('--rv-destaque'));
    faixa.addColorStop(1, hexComAlfa(cor('--rv-destaque'), 0.15));
    c.fillStyle = faixa;
    c.fillRect(0, 0, L, 10);
}

// Logo + RIVVALS à esquerda, a data numa pílula à direita; embaixo o título
// grande e o nome do grupo.
async function cabecalho(c, k) {
    const logo = await imagem(LOGO);
    if (logo) {
        c.save();
        c.beginPath();
        c.roundRect(M, 54, 60, 60, 14);
        c.clip();
        c.drawImage(logo, M, 54, 60, 60);
        c.restore();
    }
    escrever(c, MARCA, M + 76, 100, { fonte: '700 46px "Barlow Condensed"', cor: cor('--rv-texto'), max: 300 });

    if (k.subtitulo) {
        c.font = '600 28px "Barlow"';
        const largura = Math.min(c.measureText(k.subtitulo).width + 48, 560);
        retangulo(c, L - M - largura, 56, largura, 56, 28, cor('--rv-cartao-vidro'), cor('--rv-cartao-linha'));
        escrever(c, k.subtitulo, L - M - largura / 2, 94,
            { fonte: '600 28px "Barlow"', cor: cor('--rv-texto'), max: largura - 32, alinhar: 'center' });
    }

    escrever(c, k.titulo.toUpperCase(), M, 252, { fonte: '700 124px "Barlow Condensed"', cor: cor('--rv-texto'), max: L - 2 * M });
    escrever(c, k.grupo, M, 306, { fonte: '600 38px "Barlow"', cor: cor('--rv-destaque'), max: L - 2 * M });
}

async function rodape(c) {
    const texto = 'Feito no AFC Cartola · o app da nossa pelada';
    c.font = '500 28px "Barlow"';
    const larguraTexto = c.measureText(texto).width;
    const total = 40 + 14 + larguraTexto;
    const x = (L - total) / 2;
    const logo = await imagem(LOGO);
    if (logo) {
        c.globalAlpha = 0.7;
        c.drawImage(logo, x, A - 82, 40, 40);
        c.globalAlpha = 1;
    }
    escrever(c, texto, x + 54, A - 52, { fonte: '500 28px "Barlow"', cor: cor('--rv-texto-suave'), max: L - 2 * M });
}

// Escreve numa linha; se não couber em "max", diminui a fonte (até 60%) e,
// se ainda não couber, corta com "…".
function escrever(c, texto, x, y, { fonte, cor: tinta, max, alinhar = 'left' }) {
    texto = String(texto ?? '');
    c.textAlign = alinhar;
    c.textBaseline = 'alphabetic';
    c.fillStyle = tinta;
    const [peso, tamanhoPx, ...resto] = fonte.split(' ');
    let tamanho = parseInt(tamanhoPx, 10);
    const minimo = Math.round(tamanho * 0.6);
    const montar = t => `${peso} ${t}px ${resto.join(' ')}`;
    c.font = montar(tamanho);
    while (c.measureText(texto).width > max && tamanho > minimo) {
        tamanho -= 2;
        c.font = montar(tamanho);
    }
    if (c.measureText(texto).width > max) {
        while (texto.length > 1 && c.measureText(texto + '…').width > max) texto = texto.slice(0, -1);
        texto += '…';
    }
    c.fillText(texto, x, y);
}

function retangulo(c, x, y, w, h, r, preenchimento, borda) {
    c.beginPath();
    c.roundRect(x, y, w, h, r);
    if (preenchimento) { c.fillStyle = preenchimento; c.fill(); }
    if (borda) { c.strokeStyle = borda; c.lineWidth = 2; c.stroke(); }
}

// Um painel de vidro escuro (o fundo de cada bloco do cartão).
function painel(c, x, y, w, h, r = 24) {
    retangulo(c, x, y, w, h, r, cor('--rv-cartao-vidro'), cor('--rv-cartao-linha'));
}

function bolinha(c, x, y, r, preenchimento) {
    c.fillStyle = preenchimento;
    c.beginPath();
    c.arc(x, y, r, 0, Math.PI * 2);
    c.fill();
}

// O escudo vem do C# como SVG pronto (DesenhoEscudo): vira imagem.
// No AFC Cartola o escudo também pode ser uma imagem (img/time-vermelho.png):
// fica centralizada na mesma caixa (largura x 1,2), na proporção dela.
async function desenharEscudo(c, svg, x, y, largura) {
    if (!svg) return;
    const ehSvg = svg.trim().startsWith('<');
    const img = await imagem(ehSvg ? 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg) : svg);
    if (!img) return;
    if (ehSvg) { c.drawImage(img, x, y, largura, largura * 1.2); return; }
    const altura = largura * 1.2;
    const escala = Math.min(largura / img.width, altura / img.height);
    const w = img.width * escala, h = img.height * escala;
    c.drawImage(img, x + (largura - w) / 2, y + (altura - h) / 2, w, h);
}

function hexComAlfa(hex, alfa) {
    const h = hex.replace('#', '');
    const n = parseInt(h.length === 3 ? h.split('').map(x => x + x).join('') : h, 16);
    return `rgba(${(n >> 16) & 255}, ${(n >> 8) & 255}, ${n & 255}, ${alfa})`;
}

// ---------------- Times ----------------
// Os times lado a lado, dois por linha (e o "Próximo", no rodízio). Cada
// painel tem o topo na cor do time, com o escudo e o nome.
async function corpoTimes(c, k) {
    const paineis = [...k.times];
    if (k.proximo && k.proximo.length) {
        paineis.push({ nome: 'Próximo', cor: '--rv-texto-suave', escudo: null, atletas: k.proximo });
    }
    const colunas = paineis.length === 1 ? 1 : 2;
    const linhas = Math.ceil(paineis.length / colunas);
    const espaco = 24;
    const w = (L - 2 * M - espaco * (colunas - 1)) / colunas;
    const h = (FIM_CORPO - TOPO_CORPO - espaco * (linhas - 1)) / linhas;

    for (let i = 0; i < paineis.length; i++) {
        const p = paineis[i];
        const corDoTime = tinta(p.cor);
        const x = M + (i % colunas) * (w + espaco);
        const y = TOPO_CORPO + Math.floor(i / colunas) * (h + espaco);
        painel(c, x, y, w, h);

        // O topo na cor do time, sumindo para a direita.
        const escudo = Math.min(84, h * 0.2);
        const topo = escudo * 1.2 + 36;
        c.save();
        c.beginPath();
        c.roundRect(x, y, w, h, 24);
        c.clip();
        const brilho = c.createLinearGradient(x, 0, x + w, 0);
        brilho.addColorStop(0, hexComAlfa(corDoTime, 0.38));
        brilho.addColorStop(1, hexComAlfa(corDoTime, 0.04));
        c.fillStyle = brilho;
        c.fillRect(x, y, w, topo);
        c.fillStyle = corDoTime;
        c.fillRect(x, y, 8, h);
        c.restore();

        let textoX = x + 32;
        if (p.escudo) {
            await desenharEscudo(c, p.escudo, x + 28, y + 18, escudo);
            textoX += escudo + 16;
        }
        escrever(c, p.nome.toUpperCase(), textoX, y + topo / 2 + 18, {
            fonte: '700 52px "Barlow Condensed"', cor: cor('--rv-texto'), max: x + w - 28 - textoX,
        });

        // Os atletas, um por linha (a fonte diminui para caber todo mundo).
        const topoLista = y + topo + 14;
        const espacoLista = y + h - 18 - topoLista;
        const altura = Math.max(26, Math.min(54, espacoLista / Math.max(p.atletas.length, 1)));
        const fonte = Math.round(altura * 0.66);
        p.atletas.forEach((nome, j) => {
            const yy = topoLista + altura * (j + 0.75);
            escrever(c, `${j + 1}`, x + 50, yy, { fonte: `700 ${fonte}px "Barlow Condensed"`, cor: corDoTime, max: 50, alinhar: 'center' });
            escrever(c, nome, x + 50 + fonte * 1.1, yy, { fonte: `600 ${fonte}px "Barlow"`, cor: cor('--rv-texto'), max: w - 70 - fonte * 1.1 });
        });
    }
}

// ---------------- Resultado ----------------
// Com placar (dois times): o placar de TV, com os escudos, os números e
// quem fez gol embaixo de cada time. Sem placar (rodízio, 3+ times): os
// números do jogo. Depois, os destaques (artilheiro, garçom, paredão,
// xerife) e, sem placar, quem fez gol e quem jogou.
async function corpoResultado(c, k) {
    let y = TOPO_CORPO;
    if (k.placar) y = await placar(c, k.placar, k.linhas || [], y) + 24;
    if (k.numeros && k.numeros.length) y = numeros(c, k.numeros, y) + 24;
    if (k.destaques && k.destaques.length) y = await destaques(c, k.destaques, y) + 24;

    if (k.destaque) {
        retangulo(c, M, y, L - 2 * M, 96, 24, cor('--rv-positivo-fundo'), cor('--rv-cartao-linha'));
        escrever(c, k.destaque, L / 2, y + 62,
            { fonte: '700 44px "Barlow"', cor: cor('--rv-positivo'), max: L - 2 * M - 40, alinhar: 'center' });
        y += 96 + 24;
    }

    if (k.placar) return;   // os gols já foram no placar

    y = await linhas(c, k.linhas || [], y, FIM_CORPO, 72);
    quemJogou(c, k.times || [], y + 24, FIM_CORPO);
}

// O placar de TV: o brilho da cor de cada time atrás do escudo, os gols
// em duas caixas no meio e quem fez gol embaixo do nome do time.
async function placar(c, p, gols, topo) {
    const golsDe = time => gols.filter(g => g.cor && time.cor && g.cor.toLowerCase() === time.cor.toLowerCase());
    const deA = golsDe(p.a), deB = golsDe(p.b);
    const linhasDeGol = Math.min(3, Math.max(deA.length, deB.length));
    const escudo = 200;
    const h = 64 + escudo * 1.2 + 70 + (linhasDeGol ? linhasDeGol * 40 + 12 : 0) + 24;
    painel(c, M, topo, L - 2 * M, h);

    const centroA = M + 190, centroB = L - M - 190;
    c.save();
    c.beginPath();
    c.roundRect(M, topo, L - 2 * M, h, 24);
    c.clip();
    for (const [centro, time] of [[centroA, p.a], [centroB, p.b]]) {
        const brilho = c.createRadialGradient(centro, topo + 64 + escudo * 0.6, 0, centro, topo + 64 + escudo * 0.6, 320);
        brilho.addColorStop(0, hexComAlfa(tinta(time.cor), 0.42));
        brilho.addColorStop(1, hexComAlfa(tinta(time.cor), 0));
        c.fillStyle = brilho;
        c.fillRect(M, topo, L - 2 * M, h);
    }
    c.restore();

    escrever(c, 'FIM DE JOGO', L / 2, topo + 52,
        { fonte: '700 30px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: 300, alinhar: 'center' });

    await desenharEscudo(c, p.a.escudo, centroA - escudo / 2, topo + 64, escudo);
    await desenharEscudo(c, p.b.escudo, centroB - escudo / 2, topo + 64, escudo);
    const yNome = topo + 64 + escudo * 1.2 + 56;
    escrever(c, p.a.nome.toUpperCase(), centroA, yNome, { fonte: '700 50px "Barlow Condensed"', cor: cor('--rv-texto'), max: 340, alinhar: 'center' });
    escrever(c, p.b.nome.toUpperCase(), centroB, yNome, { fonte: '700 50px "Barlow Condensed"', cor: cor('--rv-texto'), max: 340, alinhar: 'center' });

    // Os gols, cada número na sua caixa.
    const caixaW = 128, caixaH = 168, yCaixa = topo + 64 + escudo * 0.6 - caixaH / 2;
    [[L / 2 - 12 - caixaW, p.golsA], [L / 2 + 12, p.golsB]].forEach(([x, n]) => {
        retangulo(c, x, yCaixa, caixaW, caixaH, 18, 'rgba(0, 0, 0, 0.45)', cor('--rv-cartao-linha'));
        escrever(c, n, x + caixaW / 2, yCaixa + caixaH / 2 + 52,
            { fonte: '700 150px "Barlow Condensed"', cor: cor('--rv-texto'), max: caixaW - 12, alinhar: 'center' });
    });

    // Quem fez gol, embaixo do time ("Maestro 2").
    for (const [centro, lista] of [[centroA, deA], [centroB, deB]]) {
        lista.slice(0, 3).forEach((g, i) => {
            const n = parseInt(g.valor, 10) || 1;
            const texto = (i === 2 && lista.length > 3) ? `+${lista.length - 2} atletas` : (n > 1 ? `${g.nome} (${n})` : g.nome);
            escrever(c, texto, centro, yNome + 46 + i * 40,
                { fonte: '500 30px "Barlow"', cor: cor('--rv-texto-suave'), max: 360, alinhar: 'center' });
        });
    }
    return topo + h;
}

// Os números do jogo num painel só, separados por linhas: o número grande
// e o nome embaixo, com a bolinha na cor do lance.
function numeros(c, itens, y) {
    const h = 148;
    painel(c, M, y, L - 2 * M, h);
    const w = (L - 2 * M) / itens.length;
    itens.forEach((n, i) => {
        const x = M + i * w;
        if (i > 0) {
            c.fillStyle = cor('--rv-cartao-linha');
            c.fillRect(x, y + 28, 2, h - 56);
        }
        escrever(c, n.valor, x + w / 2, y + 88,
            { fonte: '700 80px "Barlow Condensed"', cor: cor('--rv-texto'), max: w - 24, alinhar: 'center' });
        c.font = '600 26px "Barlow"';
        const larguraRotulo = c.measureText(n.rotulo).width;
        bolinha(c, x + w / 2 - larguraRotulo / 2 - 14, y + 119, 7, tinta(n.cor));
        escrever(c, n.rotulo, x + w / 2 + 8, y + 128,
            { fonte: '600 26px "Barlow"', cor: cor('--rv-texto-suave'), max: w - 40, alinhar: 'center' });
    });
    return y + h;
}

// O desenho do lance pintado na cor dele, sem moldura (estilo H, o mesmo
// do app desde 03/12/2026, Componentes/IconeLance): o desenho branco vira
// a forma, e a cor do lance preenche. x, y = o canto de cima à esquerda;
// lado = a largura.
function pintado(c, desenho, x, y, lado, corDoLance) {
    const tela = document.createElement('canvas');
    tela.width = tela.height = lado;
    const t = tela.getContext('2d');
    t.drawImage(desenho, 0, 0, lado, lado);
    t.globalCompositeOperation = 'source-in';   // pinta só onde tem desenho
    t.fillStyle = corDoLance;
    t.fillRect(0, 0, lado, lado);
    c.drawImage(tela, x, y);
}

// Os destaques do jogo: o desenho do lance, o título na cor dele, o nome
// grande e quanto fez. 4 destaques: 2 por linha; menos: todos numa linha.
async function destaques(c, itens, y) {
    const colunas = itens.length === 4 ? 2 : itens.length;
    const linhas = Math.ceil(itens.length / colunas);
    const espaco = 16, h = colunas >= 3 ? 196 : 150;
    const w = (L - 2 * M - espaco * (colunas - 1)) / colunas;
    for (let i = 0; i < itens.length; i++) {
        const d = itens[i];
        const x = M + (i % colunas) * (w + espaco);
        const yy = y + Math.floor(i / colunas) * (h + espaco);
        const corDoLance = tinta(d.cor);
        painel(c, x, yy, w, h, 20);
        c.save();
        c.beginPath();
        c.roundRect(x, yy, w, h, 20);
        c.clip();
        c.fillStyle = corDoLance;
        c.fillRect(x, yy, 6, h);
        c.restore();

        const desenho = await imagem(d.lance ? `img/lances/${d.lance}.webp` : null);
        if (colunas >= 3) {
            // Estreito: o desenho em cima, o texto embaixo, centralizado.
            if (desenho) pintado(c, desenho, x + w / 2 - 36, yy + 12, 72, corDoLance);
            escrever(c, d.titulo.toUpperCase(), x + w / 2, yy + 110, { fonte: '700 28px "Barlow Condensed"', cor: corDoLance, max: w - 24, alinhar: 'center' });
            escrever(c, d.nome, x + w / 2, yy + 150, { fonte: '700 36px "Barlow"', cor: cor('--rv-texto'), max: w - 24, alinhar: 'center' });
            escrever(c, d.valor, x + w / 2, yy + 182, { fonte: '500 26px "Barlow"', cor: cor('--rv-texto-suave'), max: w - 24, alinhar: 'center' });
        } else {
            const lado = 96;
            let textoX = x + 28;
            if (desenho) {
                pintado(c, desenho, x + 24, yy + (h - lado) / 2, lado, corDoLance);
                textoX += lado + 20;
            }
            const max = x + w - 20 - textoX;
            escrever(c, d.titulo.toUpperCase(), textoX, yy + 46, { fonte: '700 30px "Barlow Condensed"', cor: corDoLance, max });
            escrever(c, d.nome, textoX, yy + 96, { fonte: '700 44px "Barlow"', cor: cor('--rv-texto'), max });
            escrever(c, d.valor, textoX, yy + 132, { fonte: '500 28px "Barlow"', cor: cor('--rv-texto-suave'), max });
        }
    }
    return y + linhas * h + (linhas - 1) * espaco;
}

// Quem jogou: uma faixa por time (bolinha na cor, nome e os atletas
// separados por "·", quebrando linha). Com pouco espaço, cada time vira uma
// linha só (nome e atletas lado a lado). Sem espaço nem para isso, fica de fora.
function quemJogou(c, times, topo, fim) {
    if (!times.length) return;
    const titulo = 48;
    const espaco = 8;
    const h = (fim - topo - titulo - espaco * (times.length - 1)) / times.length;
    if (h < 48) return;
    escrever(c, 'QUEM JOGOU', M, topo + 34, { fonte: '700 34px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: L - 2 * M });

    if (h < 120) {
        const altura = Math.min(h, 72);
        times.forEach((t, i) => {
            const y = topo + titulo + i * (altura + espaco);
            const meio = y + altura / 2;
            painel(c, M, y, L - 2 * M, altura, 16);
            bolinha(c, M + 30, meio, 10, tinta(t.cor));
            escrever(c, t.nome.toUpperCase(), M + 52, meio + 12, { fonte: '700 34px "Barlow Condensed"', cor: cor('--rv-texto'), max: 220 });
            escrever(c, t.atletas.join(' · '), M + 290, meio + 10, { fonte: '500 26px "Barlow"', cor: cor('--rv-texto'), max: L - 2 * M - 310 });
        });
        return;
    }

    const altura = Math.min(h, 200);
    times.forEach((t, i) => {
        const y = topo + titulo + i * (altura + espaco);
        painel(c, M, y, L - 2 * M, altura, 16);
        bolinha(c, M + 34, y + 40, 11, tinta(t.cor));
        escrever(c, t.nome.toUpperCase(), M + 58, y + 52, { fonte: '700 40px "Barlow Condensed"', cor: cor('--rv-texto'), max: L - 2 * M - 90 });

        // Os nomes em linhas de até a largura do cartão; o que não cabe vira "+N".
        const fonte = 28, entre = 38;
        const cabem = Math.max(1, Math.floor((altura - 80) / entre));
        c.font = `500 ${fonte}px "Barlow"`;
        const max = L - 2 * M - 56;
        const linhasDeNomes = [''];
        let usados = 0;
        for (const nome of t.atletas) {
            const atual = linhasDeNomes[linhasDeNomes.length - 1];
            const junto = atual ? `${atual} · ${nome}` : nome;
            if (c.measureText(junto).width <= max) { linhasDeNomes[linhasDeNomes.length - 1] = junto; usados++; continue; }
            if (linhasDeNomes.length === cabem) break;
            linhasDeNomes.push(nome);
            usados++;
        }
        const sobra = t.atletas.length - usados;
        if (sobra > 0) linhasDeNomes[linhasDeNomes.length - 1] += ` · +${sobra}`;
        linhasDeNomes.forEach((linha, j) => {
            escrever(c, linha, M + 28, y + 98 + j * entre, { fonte: `500 ${fonte}px "Barlow"`, cor: cor('--rv-texto'), max });
        });
    });
}

// ---------------- Ranking ----------------
// ---------------- Prêmios da galera (votação pós-jogo, 0059) ----------------
// Um ladrilho por prêmio, dois por linha: a faixa no topo e o título na
// cor da categoria, o CARTÃO DO JUIZ da categoria (o mesmo do app,
// Componentes/CartaoDeVoto), quem ganhou e os votos. O principal (o Craque)
// ocupa a linha inteira, maior, com o brilho.
async function corpoPremios(c, k) {
    const itens = k.premios || [];
    if (!itens.length) return;
    const espaco = 18;
    const principal = itens[0].principal ? itens[0] : null;
    const resto = principal ? itens.slice(1) : itens;
    const linhas = Math.ceil(resto.length / 2);
    let y = TOPO_CORPO;
    const alturaPrincipal = principal ? (linhas > 3 ? 200 : 260) : 0;
    const sobra = FIM_CORPO - y - (principal ? alturaPrincipal + espaco : 0);
    const h = linhas ? Math.min(230, (sobra - espaco * (linhas - 1)) / linhas) : 0;

    if (principal) {
        await ladrilhoDePremio(c, principal, M, y, L - 2 * M, alturaPrincipal, true);
        y += alturaPrincipal + espaco;
    }
    const w = (L - 2 * M - espaco) / 2;
    for (const [i, p] of resto.entries()) {
        const x = M + (i % 2) * (w + espaco);
        const yy = y + Math.floor(i / 2) * (h + espaco);
        // Sobrou um sozinho na última linha: fica no meio.
        const sozinho = i === resto.length - 1 && resto.length % 2 === 1;
        await ladrilhoDePremio(c, p, sozinho ? (L - w) / 2 : x, yy, w, h, false);
    }
}

// As três cores do cartão da categoria (variaveis.css, --rv-cartao-voto-*).
// Categoria sem cor (não deveria acontecer): dourado ou vermelho.
function coresDoCartao(p) {
    const nome = (p.chave || '').replace(/_/g, '-');
    const meio = cor(`--rv-cartao-voto-${nome}-meio`) || (p.zoeira ? cor('--rv-negativo') : cor('--rv-atencao'));
    return {
        claro: cor(`--rv-cartao-voto-${nome}-claro`) || meio,
        meio,
        escuro: cor(`--rv-cartao-voto-${nome}-escuro`) || meio,
    };
}

// O cartão do juiz: torto, com a sombra dura, o degradê metálico, o
// reflexo de carta rara e o desenho (silhueta preta) no meio. Sem desenho:
// o emoji.
async function cartaoDoJuiz(c, p, cx, cy, largura) {
    const altura = largura * 124 / 92, raio = largura * 0.11;
    const cores = coresDoCartao(p);
    const desenho = await imagem(p.chave ? `img/votacao/${p.chave}.webp` : null);
    c.save();
    c.translate(cx, cy);
    c.rotate(-6 * Math.PI / 180);
    const x = -largura / 2, y = -altura / 2;
    c.fillStyle = 'rgba(0, 0, 0, 0.45)';
    c.beginPath();
    c.roundRect(x + largura * 0.045, y + largura * 0.065, largura, altura, raio);
    c.fill();
    c.beginPath();
    c.roundRect(x, y, largura, altura, raio);
    c.clip();
    const degrade = c.createLinearGradient(x, y, x + largura * 0.6, y + altura);
    degrade.addColorStop(0, cores.claro);
    degrade.addColorStop(0.35, cores.meio);
    degrade.addColorStop(0.7, cores.escuro);
    degrade.addColorStop(1, cores.meio);
    c.fillStyle = degrade;
    c.fillRect(x, y, largura, altura);
    if (desenho) {
        const lado = Math.min(largura * 0.82, altura * 0.8);
        c.drawImage(desenho, -lado / 2, -lado / 2, lado, lado);
    } else {
        c.textAlign = 'center';
        c.textBaseline = 'middle';
        c.font = `${Math.round(largura * 0.55)}px "Apple Color Emoji", "Segoe UI Emoji", "Noto Color Emoji", sans-serif`;
        c.fillText(p.icone, 0, 2);
    }
    const reflexo = c.createLinearGradient(x, y + altura * 0.2, x + largura, y + altura * 0.8);
    reflexo.addColorStop(0.3, 'rgba(255, 255, 255, 0)');
    reflexo.addColorStop(0.42, 'rgba(255, 255, 255, 0.55)');
    reflexo.addColorStop(0.54, 'rgba(255, 255, 255, 0)');
    c.fillStyle = reflexo;
    c.fillRect(x, y, largura, altura);
    c.restore();
}

async function ladrilhoDePremio(c, p, x, y, w, h, grande) {
    const corDoPremio = coresDoCartao(p).meio;
    painel(c, x, y, w, h, 22);
    c.save();
    c.beginPath();
    c.roundRect(x, y, w, h, 22);
    c.clip();
    if (grande) {
        const brilho = c.createRadialGradient(x + w / 2, y, 10, x + w / 2, y, w * 0.6);
        brilho.addColorStop(0, hexComAlfa(corDoPremio, 0.28));
        brilho.addColorStop(1, hexComAlfa(corDoPremio, 0));
        c.fillStyle = brilho;
        c.fillRect(x, y, w, h);
    }
    c.fillStyle = corDoPremio;
    c.fillRect(x, y, w, 8);
    c.restore();

    // O cartão do juiz à esquerda; o texto à direita.
    const largura = Math.min((h - 40) * 92 / 124, grande ? 150 : 110);
    const cx = x + 30 + largura / 2, cy = y + h / 2 + 4;
    await cartaoDoJuiz(c, p, cx, cy, largura);

    const tx = cx + largura / 2 + 28, max = x + w - 20 - tx;
    const fonteNome = grande ? 64 : Math.round(Math.min(44, h * 0.26));
    const meio = y + h / 2 + 4;
    escrever(c, p.categoria.toUpperCase(), tx, meio - fonteNome * 0.75,
        { fonte: `700 ${grande ? 34 : 26}px "Barlow Condensed"`, cor: corDoPremio, max });
    escrever(c, p.nomes, tx, meio + fonteNome * 0.3, { fonte: `700 ${fonteNome}px "Barlow Condensed"`, cor: cor('--rv-texto'), max });
    escrever(c, p.valor, tx, meio + fonteNome * 0.3 + (grande ? 44 : 34),
        { fonte: `500 ${grande ? 30 : 24}px "Barlow"`, cor: cor('--rv-texto-suave'), max });
}

async function corpoRanking(c, k) {
    let y = TOPO_CORPO;
    if (k.destaque) {
        escrever(c, k.destaque, M, y + 34, { fonte: '600 34px "Barlow"', cor: cor('--rv-atencao'), max: L - 2 * M });
        y += 56;
    }
    await linhas(c, k.linhas || [], y, FIM_CORPO, 86);
}

// Uma lista num painel só, com uma linha fina entre os itens: posição (o
// pódio com medalha), bolinha do time, escudo, nome (e detalhe) e o valor
// à direita. O 1º ganha um brilho amarelo.
// Devolve onde a lista terminou (para desenhar mais coisa embaixo).
async function linhas(c, itens, topo, fim, alturaMaxima) {
    if (!itens.length) return topo;
    const altura = Math.min(alturaMaxima, (fim - topo) / itens.length);
    const h = altura * itens.length;
    painel(c, M, topo, L - 2 * M, h);
    const medalhas = [cor('--rv-atencao'), cor('--rv-cartao-prata'), cor('--rv-cartao-bronze')];

    for (let i = 0; i < itens.length; i++) {
        const it = itens[i];
        const y = topo + i * altura;
        const meio = y + altura / 2;
        const primeiro = it.posicao === '1';

        if (primeiro) {
            c.save();
            c.beginPath();
            c.roundRect(M, topo, L - 2 * M, h, 24);
            c.clip();
            const brilho = c.createLinearGradient(M, 0, L - M, 0);
            brilho.addColorStop(0, hexComAlfa(cor('--rv-atencao'), 0.22));
            brilho.addColorStop(1, hexComAlfa(cor('--rv-atencao'), 0.02));
            c.fillStyle = brilho;
            c.fillRect(M, y, L - 2 * M, altura);
            c.restore();
        }
        if (i > 0) {
            c.fillStyle = cor('--rv-cartao-linha');
            c.fillRect(M + 24, y, L - 2 * M - 48, 2);
        }

        let x = M + 28;
        if (it.posicao) {
            const n = parseInt(it.posicao, 10);
            const r = altura * 0.27;
            if (n >= 1 && n <= 3) {
                bolinha(c, x + r, meio, r, medalhas[n - 1]);
                escrever(c, it.posicao, x + r, meio + r * 0.42, { fonte: `700 ${Math.round(r * 1.25)}px "Barlow Condensed"`, cor: cor('--rv-fundo'), max: r * 2, alinhar: 'center' });
            } else {
                escrever(c, it.posicao, x + r, meio + r * 0.42, { fonte: `700 ${Math.round(r * 1.25)}px "Barlow Condensed"`, cor: cor('--rv-texto-suave'), max: r * 2, alinhar: 'center' });
            }
            x += r * 2 + 22;
        }
        if (it.cor) {
            bolinha(c, x + 10, meio, 10, tinta(it.cor));
            x += 36;
        }
        if (it.escudo) {
            const larguraEscudo = altura * 0.58;
            await desenharEscudo(c, it.escudo, x, meio - larguraEscudo * 0.6, larguraEscudo);
            x += larguraEscudo + 20;
        }
        const larguraValor = 220;
        const fonteNome = Math.round(Math.min(36, altura * 0.42));
        const max = L - M - 28 - larguraValor - x;
        if (it.detalhe) {
            escrever(c, it.nome, x, meio - 2, { fonte: `700 ${fonteNome}px "Barlow"`, cor: cor('--rv-texto'), max });
            escrever(c, it.detalhe, x, meio + fonteNome * 0.9, { fonte: `500 ${Math.round(fonteNome * 0.72)}px "Barlow"`, cor: cor('--rv-texto-suave'), max });
        } else {
            escrever(c, it.nome, x, meio + fonteNome * 0.35, { fonte: `700 ${fonteNome}px "Barlow"`, cor: cor('--rv-texto'), max });
        }
        escrever(c, it.valor, L - M - 28, meio + fonteNome * 0.4,
            {
                fonte: `700 ${Math.round(fonteNome * 1.15)}px "Barlow Condensed"`, max: larguraValor, alinhar: 'right',
                // Valor negativo ("−3,00", o extrato da Panela) em vermelho.
                cor: /^[−-]/.test(it.valor) ? cor('--rv-negativo') : primeiro ? cor('--rv-atencao') : cor('--rv-positivo'),
            });
    }
    return topo + h;
}


// ---------------- Escalação da Panela (05/12/2026) ----------------
// O campo com as vagas, como na tela (CampoDaPanela): o ataque em cima e o
// goleiro embaixo; em cada atleta a etiqueta branca (pontos ou preço), a
// foto com anel branco, a faixa "C 1,5x" do capitão, o escudo no canto e o
// nome numa etiqueta verde escura. Vaga vazia: a bolinha tracejada com "+".
// A moldura do campo fica nas cores do escudo do dono.
async function corpoEscalacao(c, k) {
    let y = TOPO_CORPO;
    if (k.destaque) {
        escrever(c, k.destaque, M, y + 34, { fonte: '600 34px "Barlow"', cor: cor('--rv-atencao'), max: L - 2 * M });
        y += 56;
    }
    const campo = k.campo;
    if (!campo) return;

    // O campo INCLINADO, como na tela (CampoDaPanela: --rv-campo-inclinacao
    // 28deg e --rv-campo-perspectiva): o fundo mais estreito, os jogadores em pé.
    const P = projecao(M, y + 44, L - 2 * M, FIM_CORPO - 14 - (y + 44));
    gramado(c, P, campo);

    // As faixas de cima para baixo, igualmente espaçadas NA IMAGEM (no campo
    // deitado, o fundo fica apertado; assim ninguém cobre o nome de ninguém).
    // As pontas sobem um pouco (a meia-lua da tela).
    const alturas = { 1: [0.5], 2: [0.2, 0.75], 3: [0.1, 0.48, 0.85], 4: [0.07, 0.34, 0.61, 0.87] };
    const faixas = campo.faixas;
    const ts = alturas[faixas.length] || faixas.map((_, i) => (i + 0.5) / faixas.length);
    const [, yFundo] = P(0, 0), [, yPerto] = P(0, 1);
    const vDaAltura = t => {
        const alvo = yFundo + t * (yPerto - yFundo);
        let a = 0, b = 1;
        for (let n = 0; n < 30; n++) { const m = (a + b) / 2; if (P(0, m)[1] < alvo) a = m; else b = m; }
        return (a + b) / 2;
    };
    const vs = ts.map(vDaAltura);
    const raio = 48;
    for (let i = 0; i < faixas.length; i++) {
        const vagas = faixas[i];
        const [xe] = P(0.06, vs[i]), [xd] = P(0.94, vs[i]);
        for (let j = 0; j < vagas.length; j++) {
            const meio = (j + 0.5) / vagas.length;
            const ponta = vagas.length > 2 ? Math.pow((meio - 0.5) * 2, 2) : 0;
            const [cx, cy] = P(0.06 + 0.88 * meio, vs[i]);
            await vagaNoCampo(c, vagas[j], cx, cy - ponta * 18, raio, campo, (xd - xe) / vagas.length - 8);
        }
    }
}

// A perspectiva: um ponto do campo (u da esquerda para a direita, v do
// fundo para perto, de 0 a 1) vira um ponto da imagem. O campo deita 28°
// para trás (como o CSS da tela) e cabe inteiro na caixa (x, y, w, h).
function projecao(x, y, w, h) {
    const W = 1000, C = W / 0.75;                // o campo "em pé": 3/4 (--rv-campo-proporcao)
    const giro = 28 * Math.PI / 180, longe = 2600;
    const cru = (u, v) => {
        const s = (v - 0.5) * C;                 // negativo = fundo
        const z = -s * Math.sin(giro);           // o fundo vai para longe
        const k = longe / (longe + z);
        return [(u - 0.5) * W * k, s * Math.cos(giro) * k];
    };
    const [xb] = cru(1, 1), [, yt] = cru(0, 0), [, yb] = cru(0, 1);
    const escala = Math.min(w / (2 * xb), h / (yb - yt));
    const meioX = x + w / 2, baseY = y + h - (yb - yt) * escala;
    return (u, v) => {
        const [px, py] = cru(u, v);
        return [meioX + px * escala, baseY + (py - yt) * escala];
    };
}

// Um contorno do campo (uma lista de pontos u, v) como caminho.
function caminho(c, P, pontos) {
    c.beginPath();
    pontos.forEach(([u, v], i) => {
        const [px, py] = P(u, v);
        if (i === 0) c.moveTo(px, py); else c.lineTo(px, py);
    });
    c.closePath();
}

// A moldura escura com a linha na cor do clube e as bolinhas nos cantos,
// a grama com as faixas e as linhas do campo (tudo na perspectiva).
function gramado(c, P, campo) {
    const borda = 0.035, bordaV = borda * 0.75;
    const fora = [[-borda, -bordaV], [1 + borda, -bordaV], [1 + borda, 1 + bordaV], [-borda, 1 + bordaV]];
    const cor1 = campo.cor1 || cor('--rv-destaque');

    // A moldura (com um brilho na cor do clube por fora).
    c.save();
    c.shadowColor = hexComAlfa(cor1, 0.55);
    c.shadowBlur = 28;
    caminho(c, P, fora);
    c.fillStyle = '#0B0D0F';
    c.fill();
    c.restore();
    caminho(c, P, fora);
    c.lineWidth = 4;
    c.strokeStyle = cor1;
    c.stroke();
    for (const [u, v] of [[-borda / 2, -bordaV / 2], [1 + borda / 2, -bordaV / 2], [1 + borda / 2, 1 + bordaV / 2], [-borda / 2, 1 + bordaV / 2]]) {
        const [px, py] = P(u, v);
        bolinha(c, px, py, 6, cor('--rv-campo-linha'));
    }

    // A grama: as faixas cortadas, de fundo a perto.
    const faixas = 10;
    for (let i = 0; i < faixas; i++) {
        caminho(c, P, [[0, i / faixas], [1, i / faixas], [1, (i + 1) / faixas], [0, (i + 1) / faixas]]);
        c.fillStyle = i % 2 ? cor('--rv-campo-grama-escura') : cor('--rv-campo-grama');
        c.fill();
    }

    // As linhas: a volta, o meio, o círculo e as áreas (grande e pequena) dos dois lados.
    c.strokeStyle = cor('--rv-campo-linha');
    c.lineWidth = 4;
    const reta = pontos => {
        c.beginPath();
        pontos.forEach(([u, v], i) => {
            const [px, py] = P(u, v);
            if (i === 0) c.moveTo(px, py); else c.lineTo(px, py);
        });
        c.stroke();
    };
    reta([[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]]);
    reta([[0, 0.5], [1, 0.5]]);
    const circulo = [];
    for (let i = 0; i <= 48; i++) {
        const a = (i / 48) * Math.PI * 2;
        circulo.push([0.5 + 0.15 * Math.cos(a), 0.5 + 0.15 * 0.75 * Math.sin(a)]);
    }
    reta(circulo);
    for (const [largura, altura] of [[0.56, 0.14], [0.26, 0.06]]) {
        const e = (1 - largura) / 2, d = 1 - e;
        reta([[e, 0], [e, altura], [d, altura], [d, 0]]);
        reta([[e, 1], [e, 1 - altura], [d, 1 - altura], [d, 1]]);
    }
}

async function vagaNoCampo(c, v, cx, cy, r, campo, larguraMax) {
    const fonteNome = '700 28px "Barlow"';
    if (v.vazia) {
        c.save();
        c.fillStyle = cor('--rv-campo-etiqueta-forte');
        c.beginPath();
        c.arc(cx, cy, r, 0, Math.PI * 2);
        c.fill();
        c.setLineDash([10, 8]);
        c.lineWidth = 4;
        c.strokeStyle = cor('--rv-campo-linha');
        c.stroke();
        c.restore();
        escrever(c, '+', cx, cy + 22, { fonte: '700 64px "Barlow"', cor: cor('--rv-campo-linha'), max: r * 2, alinhar: 'center' });
        escrever(c, v.sigla || '', cx, cy + r + 36, { fonte: '700 24px "Barlow"', cor: cor('--rv-campo-linha'), max: larguraMax, alinhar: 'center' });
        return;
    }

    // A etiqueta branca em cima (os pontos ou o preço), com a setinha.
    if (v.etiqueta) {
        const corNumero = v.sinal === 'positivo' ? cor('--rv-etiqueta-positivo')
            : v.sinal === 'negativo' ? cor('--rv-etiqueta-negativo') : cor('--rv-etiqueta-texto');
        const seta = v.seta === 'subiu' ? '▲' : v.seta === 'caiu' ? '▼' : '';
        c.font = '700 28px "Barlow"';
        const largura = c.measureText(v.etiqueta).width + (seta ? 30 : 0) + 28;
        const ex = cx - largura / 2, ey = cy - r - 48;
        sombra(c, () => retangulo(c, ex, ey, largura, 40, 8, cor('--rv-etiqueta-fundo')));
        escrever(c, v.etiqueta, ex + 14, ey + 30, { fonte: '700 28px "Barlow"', cor: corNumero, max: largura });
        if (seta) {
            escrever(c, seta, ex + largura - 14, ey + 29, {
                fonte: '700 20px "Barlow"', alinhar: 'right', max: 30,
                cor: v.seta === 'subiu' ? cor('--rv-etiqueta-positivo') : cor('--rv-etiqueta-negativo'),
            });
        }
    }

    // A foto com o anel branco e a sombra.
    sombra(c, () => bolinha(c, cx, cy, r + 5, cor('--rv-campo-linha')));
    await foto(c, v, cx, cy, r);

    if (v.capitao) faixaDoCapitao(c, cx + r * 0.55, cy - r * 0.9);
    if (campo.escudo) await desenharEscudo(c, campo.escudo, cx + r * 0.5, cy + r * 0.2, 34);

    // O nome na etiqueta verde escura.
    c.font = fonteNome;
    const larguraNome = Math.min(c.measureText(v.nome).width + 28, larguraMax);
    retangulo(c, cx - larguraNome / 2, cy + r + 10, larguraNome, 40, 20, cor('--rv-positivo-fundo'));
    escrever(c, v.nome, cx, cy + r + 40, { fonte: fonteNome, cor: cor('--rv-campo-linha'), max: larguraNome - 20, alinhar: 'center' });
}

function sombra(c, desenhar) {
    c.save();
    c.shadowColor = cor('--rv-campo-sombra');
    c.shadowBlur = 14;
    c.shadowOffsetY = 6;
    desenhar();
    c.restore();
}

// A foto no círculo: a silhueta (pintada como no Avatar: a cor da pessoa
// ou do grupo, o fundo do círculo e os ajustes do catálogo), a foto de
// verdade ou a inicial.
async function foto(c, v, cx, cy, r) {
    const d = r * 2;
    c.save();
    c.beginPath();
    c.arc(cx, cy, r, 0, Math.PI * 2);
    c.clip();

    const desenho = v.silhueta ? await imagem(v.silhueta) : null;
    const retrato = !desenho && v.foto ? await imagem(v.foto) : null;
    if (desenho) {
        const chave = v.cores ? `--rv-silhueta-${v.cores}` : '--rv-silhueta';
        c.fillStyle = v.corFundo || cor(`${chave}-fundo`) || cor('--rv-silhueta-fundo');
        c.fillRect(cx - r, cy - r, d, d);

        // Como o CSS do Avatar: a largura da pose enche o círculo, o alto
        // em cima; desloca (% do círculo) e aumenta a partir do alto da pose.
        const tela = document.createElement('canvas');
        tela.width = tela.height = d;
        const t = tela.getContext('2d');
        const zoom = Number(v.zoom) || 1;
        t.translate(d * (v.posicaoX || 0) / 100, d * (v.posicaoY || 0) / 100);
        t.translate(d / 2, 0);
        t.scale(zoom * (v.espelhar ? -1 : 1), zoom);
        t.translate(-d / 2, 0);
        t.drawImage(desenho, 0, 0, d, d * desenho.height / desenho.width);
        t.setTransform(1, 0, 0, 1, 0, 0);
        t.globalCompositeOperation = 'source-in';
        t.fillStyle = v.corFigura || cor(`${chave}-cor`) || cor('--rv-silhueta-cor');
        t.fillRect(0, 0, d, d);
        c.drawImage(tela, cx - r, cy - r);
    } else if (!retrato && v.caminho) {
        // AFC Cartola: sem foto nem silhueta escolhida, o desenho da posição (caminho SVG 100 x 100).
        c.fillStyle = cor('--rv-silhueta-fundo');
        c.fillRect(cx - r, cy - r, d, d);
        c.translate(cx - r, cy - r);
        c.scale(d / 100, d / 100);
        c.fillStyle = cor('--rv-silhueta-cor');
        c.fill(new Path2D(v.caminho), 'evenodd');
    } else if (retrato) {
        const escala = Math.max(d / retrato.width, d / retrato.height);
        const w = retrato.width * escala, h = retrato.height * escala;
        c.drawImage(retrato, cx - w / 2, cy - h / 2, w, h);
    } else {
        c.fillStyle = cor(`--rv-avatar-${v.corDaInicial || 1}`);
        c.fillRect(cx - r, cy - r, d, d);
        escrever(c, v.inicial, cx, cy + r * 0.36, { fonte: `700 ${Math.round(r)}px "Barlow"`, cor: cor('--rv-texto'), max: d, alinhar: 'center' });
    }
    c.restore();
}

// A faixa de capitão: a tira amarela inclinada com as listras ("C 1,5x").
function faixaDoCapitao(c, x, y) {
    const texto = 'C 1,5x';
    c.save();
    c.translate(x, y);
    c.rotate(-8 * Math.PI / 180);
    c.font = '800 22px "Barlow"';
    const w = c.measureText(texto).width + 16, h = 32;
    retangulo(c, -w / 2, -h / 2, w, h, 6, cor('--rv-atencao'));
    c.lineWidth = 3;
    c.strokeStyle = cor('--rv-fundo');
    c.stroke();
    c.fillStyle = hexComAlfa(cor('--rv-fundo'), 0.35);
    c.fillRect(-w / 2 + 3, -h / 2 + 4, w - 6, 3);
    c.fillRect(-w / 2 + 3, h / 2 - 7, w - 6, 3);
    escrever(c, texto, 0, 8, { fonte: '800 22px "Barlow"', cor: cor('--rv-fundo'), max: w, alinhar: 'center' });
    c.restore();
}
