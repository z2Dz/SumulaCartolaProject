// =====================================================================
// O CARTÃO PARA COMPARTILHAR NO WHATSAPP (trazido do Rivvals, 11/12/2026).
// Adaptado para o AFC Cartola: as cores ficam aqui mesmo (PALETA, abaixo,
// as do Rivvals), a marca é a do app, os escudos podem ser uma imagem
// (img/time-vermelho.png) e as silhuetas são as do AFC Cartola (a escolhida,
// com as cores dela, ou o desenho da posição, um caminho SVG 100 x 100).
//
// Texto original do Rivvals:
//
// Desenha uma imagem 1080 x 1920 (status e story) (o tamanho que o WhatsApp e o Instagram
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

// AFC (11/12/2026): 1080 x 1920 (9:16), o tamanho do status do WhatsApp e do story do Instagram. O nome e a
// barra de resposta do story cobrem o alto e o fim da imagem: tudo fica entre SEGURO_TOPO e A - SEGURO_FIM.
const L = 1080, A = 1920, M = 64;    // largura, altura, margem
const SEGURO_TOPO = 200, SEGURO_FIM = 190;
const TOPO_CORPO = 350 + SEGURO_TOPO, FIM_CORPO = A - SEGURO_FIM - 114;

const MARCA = 'RIVVALS BY AFC', LOGO = 'icons/icon-192.png';
// O rodapé leva a marca do Rivvals (pedido do Eduardo, 11/12/2026): o logo branco (579 x 481).
const RODAPE = 'Feito no Rivvals · o app da nossa pelada', LOGO_RODAPE = 'img/logo-rivvals.svg';

let pronto = null;   // { arquivo, texto, blob, url } do último cartão preparado
let prontos = [];    // vários cartões (a prévia de arrastar para os lados); pronto = o que está na tela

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
    const feito = await desenhar(cartao);
    descartar();
    pronto = feito;
    prontos = [feito];
    return pronto.url;
}

// Vários cartões de uma vez (a prévia em que se arrasta para os lados). Devolve os links, na ordem.
// A barra de progresso da tela de Estatísticas (span.barra-progresso): o texto e quanto já foi (0 a 1).
// Sem texto: a barra some.
function avisar(el, texto, fracao) {
    if (!el) return;
    el.textContent = texto || '';
    if (!texto || fracao == null) { el.classList.remove('com-barra'); return; }
    el.classList.add('com-barra');
    el.style.setProperty('--p', String(Math.max(0, Math.min(1, fracao))));
}

// progresso (opcional): o span da barra, que enche imagem a imagem
export async function prepararVarios(cartoes, progresso) {
    const feitos = [];
    for (const [i, k] of cartoes.entries()) {
        avisar(progresso, `Desenhando as imagens… ${i + 1} de ${cartoes.length}`, i / Math.max(1, cartoes.length));
        feitos.push(await desenhar(k));
    }
    avisar(progresso, 'Pronto!', 1);
    descartar();
    prontos = feitos;
    pronto = feitos[0] ?? null;
    return feitos.map(f => f.url);
}

// A prévia de arrastar: acende a bolinha da imagem que está na tela e deixa
// ela pronta para o "Enviar". Tudo aqui no JavaScript, sem ida ao C#.
export function ligarCarrossel(trilho, bolinhas) {
    if (!trilho) return;
    const atualizar = () => {
        const i = Math.round(trilho.scrollLeft / Math.max(1, trilho.clientWidth));
        if (prontos[i]) pronto = prontos[i];
        if (bolinhas) [...bolinhas.children].forEach((b, j) => b.classList.toggle('ligada', j === i));
    };
    trilho.addEventListener('scroll', atualizar, { passive: true });
    if (bolinhas) [...bolinhas.children].forEach((b, j) => b.addEventListener('click', () =>
        trilho.scrollTo({ left: j * trilho.clientWidth, behavior: 'smooth' })));
    atualizar();
}

async function desenhar(cartao) {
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
    else if (cartao.tipo === 'atleta') await corpoAtleta(c, cartao);
    else if (cartao.tipo === 'top3') await corpoTop3(c, cartao);
    else if (cartao.tipo === 'carta') await corpoCarta(c, cartao);
    else if (cartao.tipo === 'retro') await corpoRetro(c, cartao);
    else await corpoRanking(c, cartao);

    await rodape(c);

    const blob = await new Promise(ok => tela.toBlob(ok, 'image/png'));
    return { arquivo: cartao.arquivo, texto: cartao.texto, blob, url: URL.createObjectURL(blob) };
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

// Todas as imagens da prévia de uma vez (o lote do admin no Ranking). Devolve "compartilhado", "cancelado" ou "baixado".
export async function enviarTodos() {
    if (prontos.length === 0) return 'cancelado';
    const arquivos = prontos.map(p => new File([p.blob], p.arquivo, { type: 'image/png' }));
    if (navigator.canShare && navigator.canShare({ files: arquivos })) {
        try {
            await navigator.share({ files: arquivos });
            return 'compartilhado';
        } catch (erro) {
            if (erro && erro.name === 'AbortError') return 'cancelado';
        }
    }
    // Sem compartilhar vários: baixa um por um (o navegador pode pedir para permitir vários downloads)
    for (const p of prontos) {
        const a = document.createElement('a');
        a.href = p.url;
        a.download = p.arquivo;
        document.body.appendChild(a);
        a.click();
        a.remove();
        await new Promise(ok => setTimeout(ok, 250));
    }
    return 'baixado';
}

// Só as imagens escolhidas (a prévia da retrospectiva), pelos índices na ordem da prévia.
// Devolve "compartilhado", "cancelado" ou "baixado". baixar = true baixa direto, sem abrir o compartilhar.
export async function enviarEscolhidos(indices, baixar) {
    const escolhidos = (indices || []).map(i => prontos[i]).filter(Boolean);
    if (escolhidos.length === 0) return 'cancelado';
    if (!baixar) {
        const arquivos = escolhidos.map(p => new File([p.blob], p.arquivo, { type: 'image/png' }));
        if (navigator.canShare && navigator.canShare({ files: arquivos })) {
            try {
                await navigator.share({ files: arquivos });
                return 'compartilhado';
            } catch (erro) {
                if (erro && erro.name === 'AbortError') return 'cancelado';
            }
        }
    }
    for (const p of escolhidos) {
        const a = document.createElement('a');
        a.href = p.url;
        a.download = p.arquivo;
        document.body.appendChild(a);
        a.click();
        a.remove();
        await new Promise(ok => setTimeout(ok, 250));
    }
    return 'baixado';
}

export function descartar() {
    for (const p of prontos) if (p?.url) URL.revokeObjectURL(p.url);
    if (pronto?.url && !prontos.includes(pronto)) URL.revokeObjectURL(pronto.url);
    pronto = null;
    prontos = [];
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
    c.save();
    c.translate(0, SEGURO_TOPO);
    await cabecalhoNoTopo(c, k);
    c.restore();
}

async function cabecalhoNoTopo(c, k) {
    const logo = await imagem(LOGO);
    if (logo) {
        c.save();
        c.beginPath();
        c.roundRect(M, 54, 60, 60, 14);
        c.clip();
        c.drawImage(logo, M, 54, 60, 60);
        c.restore();
    }
    escrever(c, MARCA, M + 76, 100, { fonte: '700 46px "Barlow Condensed"', cor: cor('--rv-texto'), max: 380 });

    if (k.subtitulo) {
        c.font = '600 28px "Barlow"';
        const largura = Math.min(c.measureText(k.subtitulo).width + 48, 560);
        retangulo(c, L - M - largura, 56, largura, 56, 28, cor('--rv-cartao-vidro'), cor('--rv-cartao-linha'));
        escrever(c, k.subtitulo, L - M - largura / 2, 94,
            { fonte: '600 28px "Barlow"', cor: cor('--rv-texto'), max: largura - 32, alinhar: 'center' });
    }

    // No cartão do atleta, a foto fica à direita do nome: o nome usa menos largura
    const maxTitulo = k.tipo === 'atleta' ? L - 2 * M - 270 : L - 2 * M;
    escrever(c, k.titulo.toUpperCase(), M, 252, { fonte: '700 124px "Barlow Condensed"', cor: cor('--rv-texto'), max: maxTitulo });
    escrever(c, k.grupo, M, 306, { fonte: '600 38px "Barlow"', cor: cor('--rv-destaque'), max: maxTitulo });
}

async function rodape(c) {
    const texto = RODAPE;
    c.font = '500 28px "Barlow"';
    const larguraTexto = c.measureText(texto).width;
    const hLogo = 36, wLogo = Math.round(hLogo * 579 / 481);
    const total = wLogo + 14 + larguraTexto;
    const x = (L - total) / 2;
    const logo = await imagem(LOGO_RODAPE);
    if (logo) {
        c.globalAlpha = 0.75;
        c.drawImage(logo, x, A - SEGURO_FIM - 80, wLogo, hLogo);
        c.globalAlpha = 1;
    }
    escrever(c, texto, x + wLogo + 14, A - SEGURO_FIM - 52, { fonte: '500 28px "Barlow"', cor: cor('--rv-texto-suave'), max: L - 2 * M });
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

    y = await linhas(c, k.linhas || [], y, FIM_CORPO, 84);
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
    await linhas(c, k.linhas || [], y, FIM_CORPO, 100);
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


// ---------------- Top 3 da rodada: pódio de cartas (11/12/2026) ----------------
// As três cartas no estilo da carta do jogador (Componentes/CartaDoJogador): o 1º maior e mais alto no
// meio (ouro), o 2º à esquerda (prata) e o 3º à direita (bronze). A cor já diz a colocação.
// Cada carta: a pontuação (ou a nota) e a posição no alto à esquerda, o escudo do time em que ele jogou à
// direita, a foto, o nome e os lances da partida.
const CORES_CARTA = {
    ouro: { claro: '#FFF1B0', meio: '#F5C518', escuro: '#B98A0B', tinta: '#1B1406' },
    prata: { claro: '#FFFFFF', meio: '#C9D4CE', escuro: '#7F8E87', tinta: '#14201B' },
    bronze: { claro: '#F3C9A0', meio: '#C98A4B', escuro: '#7A4A22', tinta: '#2A1608' },
    verde: { claro: '#C4F7E2', meio: '#19C98A', escuro: '#0B6E4B', tinta: '#04140D' },   // fora do pódio: a cor do app
};

// Card da rodada de um atleta (o "Gerar card" da aba Pontos Atletas): uma carta só, como as do Top 3,
// grande no meio. A cor pela colocação dele na rodada: 1º ouro, 2º prata, 3º bronze, os outros verde.
async function corpoCarta(c, k) {
    const a = (k.top3 || [])[0];
    if (!a) return;
    const nivel = CORES_CARTA[k.nivel] ? k.nivel : 'verde';
    const w = 620, h = Math.round(w * 1.46);
    const x = (L - w) / 2, y = TOPO_CORPO + Math.max(0, (FIM_CORPO - TOPO_CORPO - h) / 2);
    await cartaTop3(c, a, x, y, w, h, nivel);
}

async function corpoTop3(c, k) {
    const at = k.top3 || [];
    if (!at.length) return;
    // Proporção de carta de verdade (como a carta do perfil): alta, mas não esticada.
    // As de trás encostam um pouco por baixo da do 1º.
    const PROP = 1.46;
    const wC = 430, wL = 276, encosta = 10;
    const hC = Math.round(wC * PROP), hL = Math.round(wL * PROP);
    const xC = (L - wC) / 2, xL = xC - wL + encosta, xR = xC + wC - encosta;
    // o pódio no meio do espaço livre: o 1º mais alto, os outros com o pé um pouco mais baixo
    const pe = 70;
    const altura = hC + pe;
    const yC = TOPO_CORPO + Math.max(0, (FIM_CORPO - TOPO_CORPO - altura) / 2);
    const yL = yC + hC + pe - hL;
    // o 2º e o 3º primeiro: a sombra do 1º fica por cima deles
    if (at[1]) await cartaTop3(c, at[1], xL, yL, wL, hL, 'prata');
    if (at[2]) await cartaTop3(c, at[2], xR, yL, wL, hL, 'bronze');
    await cartaTop3(c, at[0], xC, yC, wC, hC, 'ouro');
}

async function cartaTop3(c, a, x, y, w, h, nivel) {
    const t = CORES_CARTA[nivel];
    const s = w / 360;   // tudo desenhado numa carta de 360 de largura e aumentado/diminuído
    const raio = 30 * s;

    // o corpo: o degradê metálico, com sombra
    c.save();
    c.shadowColor = 'rgba(0, 0, 0, 0.5)';
    c.shadowBlur = 40;
    c.shadowOffsetY = 14;
    const g = c.createLinearGradient(x, y, x + w * 0.75, y + h);
    g.addColorStop(0, t.claro);
    g.addColorStop(0.38, t.meio);
    g.addColorStop(0.72, t.escuro);
    g.addColorStop(1, t.meio);
    retangulo(c, x, y, w, h, raio, g);
    c.restore();

    // o brilho de carta rara: uma faixa clara na diagonal
    c.save();
    c.beginPath();
    c.roundRect(x, y, w, h, raio);
    c.clip();
    const b = c.createLinearGradient(x, y + h * 0.15, x + w, y + h * 0.75);
    b.addColorStop(0.35, 'rgba(255,255,255,0)');
    b.addColorStop(0.45, 'rgba(255,255,255,0.4)');
    b.addColorStop(0.55, 'rgba(255,255,255,0)');
    c.fillStyle = b;
    c.fillRect(x, y, w, h);
    c.restore();

    const pad = 28 * s;
    // a pontuação (ou a nota) e a posição: um pouco afastadas da borda de cima
    escrever(c, a.valor, x + pad, y + 104 * s, { fonte: `700 ${Math.round(86 * s)}px "Barlow Condensed"`, cor: t.tinta, max: w * 0.62 });
    escrever(c, a.posicao, x + pad + 2 * s, y + 144 * s, { fonte: `700 ${Math.round(36 * s)}px "Barlow Condensed"`, cor: t.tinta, max: w * 0.5 });

    // o escudo do time em que ele jogou
    if (a.escudo) {
        const img = await imagem(a.escudo);
        if (img) {
            const eh = 84 * s, ew = eh * img.width / img.height;
            c.drawImage(img, x + w - pad - ew, y + 40 * s, ew, eh);
        }
    }

    // a foto, com um aro escuro
    const r = 78 * s, cx = x + w / 2, cy = y + 240 * s;
    bolinha(c, cx, cy, r + 6 * s, 'rgba(0, 0, 0, 0.25)');
    if (a.foto) await foto(c, a.foto, cx, cy, r);

    // o nome
    escrever(c, String(a.nome).toUpperCase(), cx, y + 382 * s, { fonte: `700 ${Math.round(50 * s)}px "Barlow Condensed"`, cor: t.tinta, max: w - 2 * pad, alinhar: 'center' });

    // os lances da partida (até 5), com uma linha fina em cima
    const lances = (a.lances || []).slice(0, 5);
    if (lances.length) {
        const yl = y + 406 * s;
        c.strokeStyle = 'rgba(0, 0, 0, 0.18)';
        c.lineWidth = 2;
        c.beginPath();
        c.moveTo(x + pad, yl);
        c.lineTo(x + w - pad, yl);
        c.stroke();
        const cw = (w - 2 * pad) / lances.length;
        lances.forEach((l, i) => {
            const lx = x + pad + cw * i + cw / 2;
            escrever(c, l.valor, lx, yl + 52 * s, { fonte: `700 ${Math.round(48 * s)}px "Barlow Condensed"`, cor: t.tinta, max: cw - 6, alinhar: 'center' });
            escrever(c, l.rotulo, lx, yl + 80 * s, { fonte: `700 ${Math.round(20 * s)}px "Barlow"`, cor: hexComAlfa(t.tinta, 0.75), max: cw - 4, alinhar: 'center' });
        });
    }
}

// ---------------- Atleta (11/12/2026) ----------------
// A foto à direita do nome (com a nota da temporada num selo), os números
// (jogos, vitórias, gols, aproveitamento), dois painéis do mesmo tamanho lado
// a lado: o campo com as posições em que ele joga (esquerda) e o radar
// (direita), e embaixo os principais lances.
async function corpoAtleta(c, k) {
    const a = k.atleta;
    if (a) {
        const r = 108, cx = L - M - r - 6, cy = 238 + SEGURO_TOPO;
        bolinha(c, cx, cy, r + 8, cor('--rv-destaque'));
        bolinha(c, cx, cy, r + 3, cor('--rv-fundo'));
        await foto(c, a.foto, cx, cy, r);
        if (a.nota) {
            const n = parseFloat(String(a.nota).replace(',', '.'));
            const [fundoNota, textoNota] = corDaNota(n);
            const nx = cx + r * 0.74, ny = cy + r * 0.74;
            bolinha(c, nx, ny, 46, cor('--rv-fundo'));
            bolinha(c, nx, ny, 40, fundoNota);
            escrever(c, a.nota, nx, ny + 13, { fonte: '700 38px "Barlow Condensed"', cor: textoNota, max: 72, alinhar: 'center' });
        }
    }

    let y = TOPO_CORPO;
    if (k.numeros && k.numeros.length) y = numeros(c, k.numeros, y) + 24;

    const sobraLinhas = Math.min(4, (k.linhas || []).length) * 62;
    const w = (L - 2 * M - 24) / 2, h = Math.max(450, Math.min(800, FIM_CORPO - y - sobraLinhas - 24));
    painel(c, M, y, w, h);
    painel(c, M + w + 24, y, w, h);
    campoDePosicoes(c, a?.posicoes || [], M, y, w, h);
    radar(c, a?.radar || [], M + w + 24, y, w, h);
    y += h + 24;

    await linhas(c, (k.linhas || []).slice(0, 4), y, FIM_CORPO, 54);
}

// As cores da nota da temporada (as mesmas da tabela de Gols).
function corDaNota(n) {
    if (n >= 9) return ['#2F6FD1', '#FFFFFF'];
    if (n >= 8) return ['#19A974', '#04342C'];
    if (n >= 7) return ['#7CBF3A', '#173404'];
    if (n >= 6.5) return ['#E0C326', '#412402'];
    if (n >= 6) return ['#E08A26', '#412402'];
    return ['#E5484D', '#FFFFFF'];
}

const NOMES_POSICAO = { GOL: 'Goleiro', LAT: 'Lateral', ZAG: 'Zagueiro', MEI: 'Meia', ATA: 'Atacante' };
// Onde fica cada posição no campo em pé (o ataque em cima), em fração do campo.

// O campo das posições, como na tela (o CampoPosicoes do Rivvals): o campo em pé (ataque em cima), 68 x 105,
// com a área de cada posição dele acesa. 1ª posição: verde cheio e a sigla escura; 2ª: verde médio;
// 3ª em diante: contorno tracejado. O lateral acende os dois lados (LAT nos dois).
const AREAS_POSICAO = {
    ATA: [[10, 5, 48, 22]],
    MEI: [[18, 31, 32, 30]],
    LAT: [[2, 46, 13, 31], [53, 46, 13, 31]],   // os laterais dos lados, do meio-campo até a altura dos zagueiros
    ZAG: [[17, 65, 34, 17]],
    GOL: [[19, 88, 30, 14]],
};

function campoDePosicoes(c, posicoes, x, y, w, h) {
    const pad = 28;
    const e = Math.min((w - 2 * pad) / 68, (h - 2 * pad) / 105);
    const cw = 68 * e, ch = 105 * e;
    const x0 = x + (w - cw) / 2, y0 = y + (h - ch) / 2;
    const P = (vx, vy) => [x0 + vx * e, y0 + vy * e];

    // a grama com as faixas, com sombra
    c.save();
    c.shadowColor = 'rgba(0, 0, 0, 0.45)';
    c.shadowBlur = 28;
    c.shadowOffsetY = 12;
    retangulo(c, x0, y0, cw, ch, 3 * e, '#0F2219');
    c.restore();
    c.save();
    c.beginPath();
    c.roundRect(x0, y0, cw, ch, 3 * e);
    c.clip();
    c.fillStyle = 'rgba(255, 255, 255, 0.025)';
    for (let i = 0; i < 7; i++) c.fillRect(x0, y0 + i * 15 * e, cw, 7.5 * e);
    c.restore();

    // todas as posições no campo; só as do atleta ficam acesas (cada uma pelo lugar na lista dele)
    Object.keys(AREAS_POSICAO).forEach((sigla) => {
        const i = posicoes.indexOf(sigla);
        const nivel = i < 0 ? 0 : Math.min(i + 1, 3);
        for (const [ax, ay, aw, ah] of AREAS_POSICAO[sigla]) {
            const [rx, ry] = P(ax + 0.8, ay + 0.8);
            const rw = (aw - 1.6) * e, rh = (ah - 1.6) * e;
            c.beginPath();
            c.roundRect(rx, ry, rw, rh, 2 * e);
            if (nivel === 0) {
                // apagada: só um fundo leve, o contorno pontilhado fraco e a sigla apagada
                c.fillStyle = 'rgba(232, 239, 235, 0.03)';
                c.fill();
                c.save();
                c.setLineDash([1.1 * e, 0.9 * e]);
                c.strokeStyle = 'rgba(232, 239, 235, 0.16)';
                c.lineWidth = 0.4 * e;
                c.stroke();
                c.restore();
                const tamA = Math.min(7, aw / 3.2) * e;
                escrever(c, sigla, rx + rw / 2, ry + rh / 2 + tamA * 0.35, {
                    fonte: `700 ${Math.round(tamA)}px "Barlow Condensed"`,
                    cor: 'rgba(232, 239, 235, 0.30)',
                    max: rw - 6, alinhar: 'center'
                });
                continue;
            }
            // 1ª posição: verde cheio; as outras: fundo verde escuro com a borda pontilhada (a 2ª um pouco mais forte)
            c.fillStyle = nivel === 1 ? cor('--rv-destaque') : nivel === 2 ? 'rgba(25, 201, 138, 0.24)' : 'rgba(25, 201, 138, 0.12)';
            c.fill();
            if (nivel > 1) {
                c.save();
                c.setLineDash([1.1 * e, 0.9 * e]);
                c.strokeStyle = cor('--rv-destaque');
                c.lineWidth = 0.5 * e;
                c.stroke();
                c.restore();
            }
            const tam = Math.min(7, aw / 3.2) * e;
            escrever(c, sigla, rx + rw / 2, ry + rh / 2 + tam * 0.35, {
                fonte: `700 ${Math.round(tam)}px "Barlow Condensed"`,
                cor: nivel === 1 ? cor('--rv-fundo') : cor('--rv-positivo'),
                max: rw - 6, alinhar: 'center'
            });
        }
    });

    // as linhas do campo por cima
    c.save();
    c.strokeStyle = 'rgba(232, 239, 235, 0.28)';
    c.lineWidth = Math.max(1.5, 0.5 * e);
    const linha = (pts) => { c.beginPath(); pts.forEach(([vx, vy], i) => { const [px, py] = P(vx, vy); i ? c.lineTo(px, py) : c.moveTo(px, py); }); c.stroke(); };
    const caixa = (vx, vy, vw, vh) => { const [px, py] = P(vx, vy); c.beginPath(); c.rect(px, py, vw * e, vh * e); c.stroke(); };
    c.beginPath(); c.roundRect(...P(0.6, 0.6), 66.8 * e, 103.8 * e, 2.5 * e); c.stroke();
    linha([[0, 52.5], [68, 52.5]]);
    c.beginPath(); c.arc(...P(34, 52.5), 9.15 * e, 0, Math.PI * 2); c.stroke();
    caixa(13.85, 0.6, 40.3, 16.5);
    caixa(24.85, 0.6, 18.3, 5.5);
    caixa(13.85, 88, 40.3, 16.4);
    caixa(24.85, 98.9, 18.3, 5.5);
    // as meias-luas das áreas
    const d = Math.atan2(6.1, 7.3);
    c.beginPath(); c.arc(...P(34, 11), 9.5 * e, d, Math.PI - d); c.stroke();
    c.beginPath(); c.arc(...P(34, 94), 9.5 * e, -Math.PI + d, -d); c.stroke();
    c.restore();
}

// O radar de 5 pontas (ATT, TEC, TAC, DEF, CRE), de 0 a 100, como na tela (RadarAtributos): as voltas, a área
// dele em verde e, do lado de fora de cada ponta, a sigla e a nota numa etiqueta na cor da nota.
const COR_ATRIBUTO = v => v == null ? '#8FA39A' : v < 50 ? '#E5484D' : v < 70 ? '#F5C518' : v < 80 ? '#19C98A' : '#3EA6FF';

function radar(c, eixos, x, y, w, h) {
    if (!eixos.length) return;
    const cx = x + w / 2, cy = y + h / 2 + 10;
    const R = Math.min(w / 2 - 120, h / 2 - 90);
    const n = eixos.length;
    const ponto = (i, f) => {
        const ang = -Math.PI / 2 + i * 2 * Math.PI / n;
        return [cx + Math.cos(ang) * R * f, cy + Math.sin(ang) * R * f];
    };

    // as voltas e os raios
    c.strokeStyle = 'rgba(232, 239, 235, 0.12)';
    c.lineWidth = 2;
    for (const f of [0.25, 0.5, 0.75, 1]) {
        c.beginPath();
        for (let i = 0; i < n; i++) {
            const [px, py] = ponto(i, f);
            if (i) c.lineTo(px, py); else c.moveTo(px, py);
        }
        c.closePath();
        c.stroke();
    }
    for (let i = 0; i < n; i++) {
        const [px, py] = ponto(i, 1);
        c.beginPath();
        c.moveTo(cx, cy);
        c.lineTo(px, py);
        c.stroke();
    }

    // a área dele (atributo sem nota fica no centro)
    if (eixos.some(e => e.valor != null)) {
        c.beginPath();
        eixos.forEach((e, i) => {
            const [px, py] = ponto(i, Math.max(0.02, (e.valor ?? 0) / 100));
            if (i) c.lineTo(px, py); else c.moveTo(px, py);
        });
        c.closePath();
        c.fillStyle = hexComAlfa(cor('--rv-destaque'), 0.25);
        c.fill();
        c.strokeStyle = cor('--rv-destaque');
        c.lineWidth = 4;
        c.stroke();
    }

    // "ATT [71]" do lado de fora de cada ponta (a etiqueta fica do lado do radar)
    const lS = 52, lE = 56, alt = 38, folga = 8;
    eixos.forEach((e, i) => {
        const [px, py] = ponto(i, 1);
        const lado = Math.abs(px - cx) < 1 ? 0 : px > cx ? 1 : -1;
        const meioY = py + (py < cy - 1 ? -30 : py > cy + 1 ? 30 : 0);
        const total = lS + folga + lE;
        const x0 = lado === 0 ? px - total / 2 : lado === 1 ? px + 20 : px - 20 - total;
        const [xS, xE] = lado === 1 ? [x0 + lE + folga, x0] : [x0, x0 + lS + folga];
        escrever(c, e.sigla, xS + lS / 2, meioY + 9, { fonte: '700 26px "Barlow"', cor: cor('--rv-texto-suave'), max: lS + 10, alinhar: 'center' });
        retangulo(c, xE, meioY - alt / 2, lE, alt, 7, COR_ATRIBUTO(e.valor));
        escrever(c, e.valor == null ? '–' : String(e.valor), xE + lE / 2, meioY + 10, { fonte: '800 26px "Barlow"', cor: '#04140D', max: lE - 6, alinhar: 'center' });
    });
}

// ---------------- Escalação da Panela (05/12/2026) ----------------
// O campo com as vagas, como na tela (CampoDaPanela): o ataque em cima e o
// goleiro embaixo; em cada atleta a etiqueta branca (pontos ou preço), a
// foto com anel branco, a faixa "C 1,5x" do capitão, o escudo no canto e o
// nome numa etiqueta verde escura. Vaga vazia: a bolinha tracejada com "+".
// A moldura do campo fica nas cores do escudo do dono.
// jogadores (só o vídeo): cada jogador vai para uma camada pequena própria, com a faixa (para entrar do goleiro ao ataque)
async function corpoEscalacao(c, k, jogadores) {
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
    const alturas = { 1: [0.5], 2: [0.2, 0.75], 3: [0.1, 0.48, 0.85], 4: [0.07, 0.34, 0.61, 0.87], 5: [0.06, 0.27, 0.48, 0.69, 0.89] };
    const faixas = campo.faixas;
    const ts = campo.alturas || alturas[faixas.length] || faixas.map((_, i) => (i + 0.5) / faixas.length);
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
            // Com as alturas da tática: o ataque com as pontas mais atrás, meio e defesa com as pontas adiantadas
            const curva = !campo.alturas ? 18 : i === 0 ? -34 : i === faixas.length - 1 ? 0 : 30;
            const [cx, cy] = P(0.06 + 0.88 * meio, vs[i]);
            const larguraMax = (xd - xe) / vagas.length - 8, vy = cy - ponta * curva;
            if (jogadores) {
                const w = Math.ceil(Math.max(2 * raio + 24, larguraMax + 12)), h = 2 * raio + 130;
                const x0 = Math.floor(cx - w / 2), y0 = Math.floor(vy - raio - 60);
                const t = document.createElement('canvas');
                t.width = w; t.height = h;
                const ct = t.getContext('2d');
                ct.translate(-x0, -y0);
                await vagaNoCampo(ct, vagas[j], cx, vy, raio, campo, larguraMax);
                jogadores.push({ faixa: i, cx, cy: vy, raio, peca: { fonte: t, sx: 0, sy: 0, x: x0, y: y0, w, h, efeito: 'pop', dur: 0.55 } });
            } else await vagaNoCampo(c, vagas[j], cx, vy, raio, campo, larguraMax);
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


// =====================================================================
// A RETROSPECTIVA DA TEMPORADA (tipo "retro", Models/Retrospectiva.cs, 12/12/2026)
// Os blocos empilhados de cima para baixo: o número grande, os quadradinhos, as barras Vermelho x Amarelo,
// o placar da maior goleada, o craque (foto grande) e as linhas com a foto do atleta. Se não couber tudo,
// as linhas e os quadradinhos encolhem.
// =====================================================================

// As cores dos cartões da votação (as mesmas de css/components/medalhas.css, .cv-*)
const CORES_VOTO = {
    craque: ['#FFE7A0', '#E8C26A', '#9C7426'], garcom: ['#A8FFE0', '#1FE3A0', '#0A7A55'],
    bola_murcha: ['#FFC79A', '#F08A3C', '#8E3F0F'], fominha: ['#EEFFA0', '#B5E61D', '#5E7A0A'],
    reclamao: ['#FF9A9E', '#D93A40', '#6E1418'], mascarado: ['#D9BDFF', '#A46BF0', '#4E2390'],
    cone: ['#FFC2E0', '#F06BAE', '#8A2257'], pipoqueiro: ['#A0F4FF', '#22C7E0', '#0B6878'],
};

const RETRO_ESPACO = 22;

// grupos (só o vídeo da retrospectiva): em vez de desenhar tudo, guarda as peças de cada bloco para entrarem uma a uma.
// Os blocos "vivos" (números que contam, o placar) não vão para a camada: o vídeo desenha a cada quadro.
async function corpoRetro(c, k, grupos) {
    const blocos = k.blocos || [];
    let fim = FIM_CORPO;
    if (k.observacao) {
        escrever(c, k.observacao, L / 2, FIM_CORPO + 6, { fonte: '500 26px "Barlow"', cor: cor('--rv-texto-suave'), max: L - 2 * M, alinhar: 'center' });
        fim -= 40;
    }

    // As alturas: primeiro a natural; se passar, encolhe as linhas (até 92) e os quadradinhos (até 112)
    const disponivel = fim - TOPO_CORPO - RETRO_ESPACO * Math.max(0, blocos.length - 1);
    // A tabela sozinha na imagem: as linhas crescem (até 100) para ocupar o espaço
    if (blocos.length === 1 && blocos[0].tipo === 'tabela') {
        const n = Math.ceil((blocos[0].linhas || []).length / (blocos[0].colunas || 1));
        blocos[0].alturaDaLinha = Math.max(TABELA_H, Math.min(100, Math.floor((disponivel + TABELA_ESPACO) / Math.max(1, n)) - TABELA_ESPACO));
    }
    let linhaH = 128, gradeH = 150;
    const total = () => blocos.reduce((s, b) => s + alturaDoBloco(b, linhaH, gradeH), 0);
    // As trilhas (quadradinhos dos jogos): o menor número por fileira (quadrados maiores) que ainda cabe
    const trilhas = blocos.filter(b => b.tipo === 'trilha');
    if (trilhas.length) {
        const outros = blocos.filter(b => b.tipo !== 'trilha').reduce((s, b) => s + alturaDoBloco(b, 120, 150), 0);
        const cada = (disponivel - outros) / trilhas.length;
        for (const b of trilhas) {
            b.porFileira = TRILHA_POR_FILEIRA;
            for (let p = 8; p <= TRILHA_POR_FILEIRA; p++) {
                b.porFileira = p;
                if (alturaDaTrilha(b) <= cada) break;
            }
        }
    }
    // As sequências: a linha do dono e os quadradinhos dos jogos encolhem juntos até caber
    const seqs = blocos.filter(b => b.tipo === 'sequencia');
    if (seqs.length) {
        // A linha do dono e a linha do tempo encolhem juntas até caber
        let cab = 128, trilho = 72;
        const ajustar = () => seqs.forEach(b => { b.cabH = cab; b.trilhoH = trilho; });
        ajustar();
        while (total() > disponivel && (trilho > 48 || cab > 92)) { if (trilho > 48) trilho -= 2; if (cab > 92) cab -= 2; ajustar(); }
    }
    for (const b of blocos.filter(temPerfil)) {
        b.alturaPerfil = 300;
        const minimo = blocos.reduce((s, x) => s + alturaDoBloco(x, 92, 112), 0);
        b.alturaPerfil = Math.max(300, Math.min(520, 300 + disponivel - minimo - 40));
    }
    while (total() > disponivel && (linhaH > 92 || gradeH > 112)) {
        if (linhaH > 92) linhaH -= 2;
        if (gradeH > 112 && linhaH <= 110) gradeH -= 2;
    }
    // Sobrou lugar: as linhas e os quadradinhos crescem um pouco, e o resto vira espaço entre os blocos.
    // Imagem só de linhas, com até 6 (os tops, o rei do clássico): as linhas podem crescer mais
    const soLinhas = blocos.every(b => b.tipo === 'linhas') && blocos.reduce((s, b) => s + (b.linhas || []).length, 0) <= 6;
    const linhaMax = soLinhas ? 176 : 146;
    while (total() < disponivel - 4 && (linhaH < linhaMax || gradeH < 186)) {
        const antes = total();
        if (linhaH < linhaMax) linhaH += 2;
        if (gradeH < 186) gradeH += 2;
        if (total() > disponivel) { if (linhaH > 128) linhaH -= 2; if (gradeH > 150) gradeH -= 2; break; }
        if (total() === antes) break;
    }
    const folga = blocos.length > 1 ? Math.min(60, Math.max(0, (disponivel - total()) / (blocos.length - 1))) : 0;

    let y = TOPO_CORPO;
    for (const b of blocos) {
        const h = alturaDoBloco(b, linhaH, gradeH);
        if (grupos) {
            const g = pecasDoBloco(c.canvas, b, y, h, linhaH, gradeH);
            grupos.push(g);
            if (g.depois?.length) grupos.push({ peso: 0.8, itens: g.depois });
        }
        if (grupos && BLOCOS_VIVOS.includes(b.tipo)) { y += h + RETRO_ESPACO + folga; continue; }
        if (b.tipo === 'numero') retroNumero(c, b, y, h);
        else if (b.tipo === 'grade') retroGrade(c, b.itens || [], b.colunas || 2, M, y, L - 2 * M, gradeH);
        else if (b.tipo === 'barra') retroBarra(c, b, y);
        else if (b.tipo === 'placar') await retroPlacar(c, b, y, h);
        else if (b.tipo === 'craque') await retroCraque(c, b, y, gradeH, !!grupos);
        else if (b.tipo === 'linhas') await retroLinhas(c, b.linhas || [], y, linhaH);
        else if (b.tipo === 'tabela') await retroTabela(c, b.linhas || [], b.colunas || 1, y, b.alturaDaLinha || TABELA_H);
        else if (b.tipo === 'mini') await retroMini(c, b.linhas || [], b.colunas || 2, y, linhaH);
        else if (b.tipo === 'duelo') await retroDuelo(c, b, y, h);
        else if (b.tipo === 'trilha') retroTrilha(c, b, y);
        else if (b.tipo === 'sequencia') await retroSequencia(c, b, y);
        else if (b.tipo === 'calendario') await retroCalendario(c, b.meses || [], b.colunas || 3, y, gradeH);
        y += h + RETRO_ESPACO + folga;
    }
    if (grupos && k.observacao) grupos.push({ peso: 0.4, itens: [regiao(c.canvas, 0, FIM_CORPO - 34, L, 52, 'subir')] });
}

const RETRO_LINHA_ESPACO = 14;

// A trilha: um quadradinho por jogo da pessoa no período, em fileiras de até 20 (G = marcou, N = não marcou;
// V/E/D = o resultado), a maior sequência com a borda amarela. Embaixo, a legenda.
// Quantos por fileira: o corpoRetro escolhe (b.porFileira) para os quadradinhos ficarem o maior possível no espaço que sobra
const TRILHA_POR_FILEIRA = 20, TRILHA_ESPACO = 8;
function porFileiraDaTrilha(b) { return b.porFileira || TRILHA_POR_FILEIRA; }
function ladoDaTrilha(b) {
    const p = porFileiraDaTrilha(b);
    return Math.min(110, ((L - 2 * M) - TRILHA_ESPACO * (p - 1)) / p);
}
function alturaDaTrilha(b) {
    const fileiras = Math.ceil(Math.max(1, (b.valor || '').length) / porFileiraDaTrilha(b));
    return fileiras * (ladoDaTrilha(b) + TRILHA_ESPACO) + 44;
}
function retroTrilha(c, b, y) {
    const letras = (b.valor || '').split('');
    const lado = ladoDaTrilha(b), TRILHA_POR_FILEIRA = porFileiraDaTrilha(b);
    const cores = { G: cor('--rv-destaque'), N: '#2A3530', V: cor('--rv-destaque'), E: '#5B6B64', D: '#E5484D' };
    const ini = b.golsA || 0, fim = ini + (b.golsB || 0);
    letras.forEach((l, i) => {
        const x = M + (i % TRILHA_POR_FILEIRA) * (lado + TRILHA_ESPACO), yy = y + Math.floor(i / TRILHA_POR_FILEIRA) * (lado + TRILHA_ESPACO);
        retangulo(c, x, yy, lado, lado, 8, cores[l] || '#2A3530');
        if (i >= ini && i < fim) {
            c.save();
            c.lineWidth = 5;
            c.strokeStyle = cor('--rv-atencao');
            c.beginPath();
            c.roundRect(x - 1, yy - 1, lado + 2, lado + 2, 9);
            c.stroke();
            c.restore();
        }
        if (b.detalhe === 'resultados')
            escrever(c, l, x + lado / 2, yy + lado * 0.68, { fonte: `700 ${Math.round(lado * 0.5)}px "Barlow Condensed"`, cor: l === 'E' ? '#FFFFFF' : '#0B0D0F', max: lado, alinhar: 'center' });
    });
    const fileiras = Math.ceil(letras.length / TRILHA_POR_FILEIRA);
    const legenda = b.detalhe === 'gols' ? `${b.rotulo || ''} · verde = marcou · amarelo = a sequência`
        : `${b.rotulo || ''} · V vitória · E empate · D derrota · amarelo = a sequência`;
    escrever(c, legenda, M, y + fileiras * (lado + TRILHA_ESPACO) + 26, { fonte: '500 24px "Barlow"', cor: cor('--rv-texto-suave'), max: L - 2 * M });
}

// A sequência: a linha do dono (como nas outras imagens) e, embaixo, a LINHA DO TEMPO do período: os meses (ou os dias,
// ou os anos) em colunas, um traço por jogo na data em que foi (verde = marcou / venceu / estava; cinza = empate;
// vermelho = derrota; escuro = não marcou / faltou) e a sequência numa faixa amarela, com as datas do começo e do fim.
const SEQ_DATAS = 32, SEQ_EIXO = 30;
function alturaDaSequencia(b) { return (b.cabH || 128) + 10 + SEQ_DATAS + (b.trilhoH || 72) + SEQ_EIXO; }
function trilhoDaSequencia(b, y) {
    const t = y + (b.cabH || 128) + 10 + SEQ_DATAS;
    return { x: M, y: t, w: L - 2 * M, h: b.trilhoH || 72 };
}
async function retroSequencia(c, b, y) {
    const l = (b.linhas || [])[0];
    if (l) await retroLinha(c, l, M, y, L - 2 * M, b.cabH || 128);
    const tr = trilhoDaSequencia(b, y), eixo = b.eixo || [], tempo = b.tempo || [], itens = b.itens || [];
    const pad = 14, xDe = f => tr.x + pad + f * (tr.w - 2 * pad);
    // O fundo: as colunas do período, uma sim outra não um pouco mais claras, e os rótulos embaixo
    retangulo(c, tr.x, tr.y, tr.w, tr.h, 14, '#0F1C18');
    const col = (tr.w - 2 * pad) / Math.max(1, eixo.length);
    eixo.forEach((rot, i) => {
        if (i % 2 === 0) { c.fillStyle = 'rgba(255,255,255,.035)'; c.fillRect(tr.x + pad + i * col, tr.y + 6, col, tr.h - 12); }
        escrever(c, rot, tr.x + pad + (i + 0.5) * col, tr.y + tr.h + 24, { fonte: '600 20px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: col, alinhar: 'center' });
    });
    // A faixa da sequência
    const ini = b.golsA || 0, fim = ini + (b.golsB || 0) - 1;
    const passo = itens.length > 1 ? (tr.w - 2 * pad) / itens.length : 30;
    const traco = Math.max(5, Math.min(14, passo * 0.55));
    if (fim >= ini && tempo[ini] !== undefined) {
        const x0 = xDe(tempo[ini]) - traco, x1 = xDe(tempo[fim]) + traco;
        retangulo(c, x0, tr.y + 4, x1 - x0, tr.h - 8, 10, hexComAlfa(cor('--rv-atencao'), 0.16));
        c.save(); c.lineWidth = 4; c.strokeStyle = cor('--rv-atencao');
        c.beginPath(); c.roundRect(x0, tr.y + 4, x1 - x0, tr.h - 8, 10); c.stroke(); c.restore();
        // As datas em cima: nas pontas; faixa curta, as duas juntas no meio
        const fonte = '700 26px "Barlow Condensed"', amarelo = cor('--rv-atencao'), yd = tr.y - 10;
        const de = itens[ini]?.valor || '', ate = itens[fim]?.valor || '';
        if (x1 - x0 < 150) escrever(c, `${de} – ${ate}`, Math.min(Math.max((x0 + x1) / 2, M + 60), L - M - 60), yd, { fonte, cor: amarelo, max: 160, alinhar: 'center' });
        else {
            escrever(c, de, Math.max(x0, M), yd, { fonte, cor: amarelo, max: 90 });
            escrever(c, ate, Math.min(x1, L - M), yd, { fonte, cor: amarelo, max: 90, alinhar: 'right' });
        }
    }
    // Os jogos
    const cores = { G: cor('--rv-destaque'), V: cor('--rv-destaque'), E: '#8A9A93', D: '#E5484D', N: '#33413C' };
    itens.forEach((it, i) => {
        const x = xDe(tempo[i] ?? 0) - traco / 2, dentro = i >= ini && i <= fim;
        const h = dentro ? tr.h - 26 : tr.h - 34;
        retangulo(c, x, tr.y + (tr.h - h) / 2, traco, h, Math.min(5, traco / 2), cores[it.cor] || cores.N);
    });
}

function alturaDoBloco(b, linhaH, gradeH) {
    const linhasDaGrade = n => Math.ceil(n / (b.colunas || 2));
    switch (b.tipo) {
        case 'numero': return 200;
        case 'grade': { const n = linhasDaGrade((b.itens || []).length); return n * gradeH + (n - 1) * 14; }
        case 'barra': return 112;
        case 'placar': return 230;
        case 'craque': {
            const n = linhasDaGrade((b.itens || []).length);
            const base = (temPerfil(b) ? CRAQUE_TOPO_COMPACTO : CRAQUE_TOPO) + 24 + n * gradeH + (n - 1) * 14;
            return temPerfil(b) ? base + 24 + (b.alturaPerfil || 360) + ((b.barras || []).length ? 24 + CRAQUE_BARRAS_H : 0) : base;
        }
        case 'linhas': { const n = (b.linhas || []).length; return n * linhaH + Math.max(0, n - 1) * RETRO_LINHA_ESPACO; }
        case 'tabela': { const n = Math.ceil((b.linhas || []).length / (b.colunas || 1)); return n * (b.alturaDaLinha || TABELA_H) + Math.max(0, n - 1) * TABELA_ESPACO; }
        case 'mini': { const n = Math.ceil((b.linhas || []).length / (b.colunas || 2)); return n * linhaH + Math.max(0, n - 1) * RETRO_LINHA_ESPACO; }
        case 'duelo': return 170;
        case 'perfis': return PERFIS_H;
        case 'trilha': return alturaDaTrilha(b);
        case 'sequencia': return alturaDaSequencia(b);
        case 'calendario': { const n = Math.ceil((b.meses || []).length / (b.colunas || 3)); return n * gradeH + (n - 1) * 14; }
        default: return 0;
    }
}

function espacar(c, px) { if ('letterSpacing' in c) c.letterSpacing = `${px}px`; }

// O número grande (os gols do ano) com o rótulo ao lado
function retroNumero(c, b, y, h) {
    c.font = '700 230px "Barlow Condensed"';
    const w = c.measureText(b.valor).width;
    escrever(c, b.valor, M - 6, y + h - 12, { fonte: '700 230px "Barlow Condensed"', cor: cor('--rv-destaque'), max: L - 2 * M - 260 });
    const x = M + Math.min(w, L - 2 * M - 260) + 26;
    escrever(c, (b.rotulo || '').toUpperCase(), x, y + h - 84, { fonte: '700 64px "Barlow Condensed"', cor: cor('--rv-texto'), max: L - M - x });
    if (b.detalhe) escrever(c, b.detalhe.toUpperCase(), x, y + h - 30, { fonte: '600 40px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: L - M - x });
}

// Os quadradinhos: o número em cima, o rótulo embaixo
// centro (o craque): o número e o rótulo centralizados; rótulo que não cabe numa linha quebra em duas
function retroGrade(c, itens, colunas, x0, y0, largura, h, centro = false) {
    const espaco = 14;
    const w = (largura - espaco * (colunas - 1)) / colunas;
    itens.forEach((it, i) => {
        const x = x0 + (i % colunas) * (w + espaco), y = y0 + Math.floor(i / colunas) * (h + espaco);
        painel(c, x, y, w, h, 22);
        const rotulo = (it.rotulo || '').toUpperCase();
        if (!centro) {
            escrever(c, it.valor, x + 26, y + h * 0.56, { fonte: `700 ${Math.round(h * 0.52)}px "Barlow Condensed"`, cor: it.cor || cor('--rv-texto'), max: w - 44 });
            espacar(c, 1.5);
            escrever(c, rotulo, x + 26, y + h - 24, { fonte: '600 24px "Barlow"', cor: cor('--rv-texto-suave'), max: w - 44 });
            espacar(c, 0);
            return;
        }
        const cx = x + w / 2, max = w - 20;
        espacar(c, 1.5);
        c.font = '600 22px "Barlow"';
        const palavras = rotulo.split(' ');
        let linhas = [rotulo];
        if (c.measureText(rotulo).width > max && palavras.length > 1) {
            // Quebra no espaço que deixa as duas linhas mais parecidas
            let melhor = 1, diferenca = Infinity;
            for (let k = 1; k < palavras.length; k++) {
                const d = Math.abs(c.measureText(palavras.slice(0, k).join(' ')).width - c.measureText(palavras.slice(k).join(' ')).width);
                if (d < diferenca) { diferenca = d; melhor = k; }
            }
            linhas = [palavras.slice(0, melhor).join(' '), palavras.slice(melhor).join(' ')];
        }
        espacar(c, 0);
        const duas = linhas.length > 1;
        escrever(c, it.valor, cx, y + h * (duas ? 0.5 : 0.56), { fonte: `700 ${Math.round(h * (duas ? 0.46 : 0.52))}px "Barlow Condensed"`, cor: it.cor || cor('--rv-texto'), max, alinhar: 'center' });
        espacar(c, 1.5);
        linhas.forEach((l, k) => escrever(c, l, cx, y + h - 20 - (linhas.length - 1 - k) * 24, { fonte: '600 22px "Barlow"', cor: cor('--rv-texto-suave'), max, alinhar: 'center' }));
        espacar(c, 0);
    });
}

// A barra Vermelho x (empate) x Amarelo
function retroBarra(c, b, y) {
    espacar(c, 2);
    escrever(c, (b.rotulo || '').toUpperCase(), M, y + 30, { fonte: '700 28px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: L - 2 * M });
    espacar(c, 0);
    const partes = (b.partes || []).filter(p => p.valor > 0);
    const soma = partes.reduce((s, p) => s + p.valor, 0);
    const by = y + 48, bh = 64, largura = L - 2 * M;
    if (!soma) return;
    // Cada pedaço tem um mínimo, para o número caber
    const minimo = 90;
    let ws = partes.map(p => Math.max(minimo, largura * p.valor / soma));
    const sobra = ws.reduce((s, w) => s + w, 0) - largura;
    if (sobra > 0) {
        const grandes = ws.map(w => Math.max(0, w - minimo)), somaG = grandes.reduce((s, g) => s + g, 0) || 1;
        ws = ws.map((w, i) => w - sobra * grandes[i] / somaG);
    }
    c.save();
    c.beginPath();
    c.roundRect(M, by, largura, bh, 16);
    c.clip();
    let x = M;
    partes.forEach((p, i) => {
        c.fillStyle = p.cor;
        c.fillRect(x, by, ws[i] + 1, bh);
        escrever(c, String(p.valor), x + ws[i] / 2, by + bh / 2 + 15, { fonte: '700 44px "Barlow Condensed"', cor: p.corTexto || '#FFFFFF', max: ws[i] - 10, alinhar: 'center' });
        x += ws[i];
    });
    c.restore();
}

// A maior goleada: os escudos e o placar
async function retroPlacar(c, b, y, h) {
    painel(c, M, y, L - 2 * M, h, 26);
    // No vídeo, a cada gol: o painel acende e o rótulo vira "GOL! FULANO" (b.destaque de 1 a 0)
    const gol = (b.destaque || 0) > 0;
    if (gol) retangulo(c, M, y, L - 2 * M, h, 26, hexComAlfa(cor('--rv-destaque'), 0.22 * b.destaque));
    espacar(c, 2);
    escrever(c, (b.rotulo || '').toUpperCase(), L / 2, y + (gol ? 58 : 52), {
        fonte: gol ? '700 46px "Barlow Condensed"' : '600 28px "Barlow"', cor: gol ? cor('--rv-destaque') : cor('--rv-texto-suave'),
        max: L - 2 * M - 40, alinhar: 'center' });
    espacar(c, 0);
    const meio = y + 52 + (h - 52) / 2;
    const texto = `${b.golsA}  x  ${b.golsB}`;
    c.font = '700 140px "Barlow Condensed"';
    const w = c.measureText(texto).width;
    // No vídeo, a cada gol (b.pulo de 1 a 0, b.ladoDoGol 'V' ou 'A'): o placar dá um pulo e o escudo de quem marcou brilha
    const pulo = b.pulo || 0, kt = 1 + 0.14 * pulo;
    c.save();
    c.translate(L / 2, meio + 10);
    c.scale(kt, kt);
    c.translate(-L / 2, -(meio + 10));
    escrever(c, texto, L / 2, meio + 50, { fonte: '700 140px "Barlow Condensed"', cor: cor('--rv-texto'), max: 460, alinhar: 'center' });
    c.restore();
    const lado = 116;
    const [ev, ea] = await Promise.all([imagem('img/time-vermelho.png'), imagem('img/time-amarelo.png')]);
    const meia = Math.min(w, 460) / 2;
    // O escudo cresce para fora (sem encostar no placar)
    const escudo = (img, x, deQuem, tinta) => {
        const k = b.ladoDoGol === deQuem ? pulo : 0, cx = x + lado / 2 + (deQuem === 'V' ? -1 : 1) * 0.12 * lado * k;
        if (k > 0) {
            const brilho = c.createRadialGradient(cx, meio, lado * 0.3, cx, meio, lado * 1.1);
            brilho.addColorStop(0, hexComAlfa(tinta, 0.75 * k));
            brilho.addColorStop(1, hexComAlfa(tinta, 0));
            c.fillStyle = brilho;
            c.fillRect(cx - lado * 1.2, meio - lado * 1.2, lado * 2.4, lado * 2.4);
        }
        if (!img) return;
        const t = lado * (1 + 0.24 * k);
        c.drawImage(img, cx - t / 2, meio - t / 2, t, t);
    };
    escudo(ev, L / 2 - meia - 40 - lado, 'V', cor('--rv-negativo'));
    escudo(ea, L / 2 + meia + 40, 'A', cor('--rv-atencao'));
}

// No vídeo do "Quem decidiu": embaixo das linhas, o campo e o radar de cada premiado, um de cada vez
const PERFIS_H = 480, PERFIS_CABECA = 76;
function perfilNoVideo(c, pf, y, p) {
    escrever(c, (pf.valor || '').toUpperCase(), M + 4, y + 50, { fonte: '700 58px "Barlow Condensed"', cor: cor('--rv-texto'), max: (L - 2 * M) * 0.45 });
    c.font = '700 58px "Barlow Condensed"';
    const wn = Math.min(c.measureText((pf.valor || '').toUpperCase()).width, (L - 2 * M) * 0.45);
    espacar(c, 1);
    escrever(c, (pf.rotulo || '').toUpperCase(), M + 4 + wn + 22, y + 48, { fonte: '700 28px "Barlow Condensed"', cor: cor('--rv-destaque'), max: L - 2 * M - wn - 30 });
    espacar(c, 0);
    const yp = y + PERFIS_CABECA, w = (L - 2 * M - 24) / 2, h = PERFIS_H - PERFIS_CABECA;
    painel(c, M, yp, w, h);
    campoDePosicoes(c, pf.posicoes || [], M, yp, w, h);
    painel(c, M + w + 24, yp, w, h);
    radar(c, (pf.radar || []).map(e => ({ ...e, valor: e.valor == null ? null : Math.round(e.valor * suavizar(p)) })), M + w + 24, yp, w, h);
}

// O contorno verde em volta de uma linha (o premiado da vez, quem acabou de marcar)
function acenderLinha(c, bl, i, k, agora) {
    if (!bl || bl._y == null || i == null || i < 0 || k <= 0) return;
    // Só depois que a linha entrou na tela
    const pl = bl._pecas?.[i];
    if (pl && agora != null && agora < pl.t0 + pl.dur * 0.7) return;
    const y = bl._y + i * (bl._h + RETRO_LINHA_ESPACO);
    c.save();
    c.globalAlpha *= k;
    retangulo(c, M, y, L - 2 * M, bl._h, 22, hexComAlfa(cor('--rv-destaque'), 0.16));
    c.lineWidth = 5;
    c.strokeStyle = cor('--rv-destaque');
    c.beginPath();
    c.roundRect(M, y, L - 2 * M, bl._h, 22);
    c.stroke();
    c.restore();
}

// No vídeo: a foto do craque com um zoom lento (de 125% para 100%) e um brilho dourado pulsando atrás. p de 0 a 1
async function fotoDoCraque(c, b, cx, cy, r, p) {
    const pulso = 0.5 + 0.5 * Math.sin(p * Math.PI * 6);
    const brilho = c.createRadialGradient(cx, cy, r * 0.7, cx, cy, r * (1.55 + 0.12 * pulso));
    brilho.addColorStop(0, hexComAlfa(cor('--rv-atencao'), 0.4 + 0.2 * pulso));
    brilho.addColorStop(1, hexComAlfa(cor('--rv-atencao'), 0));
    c.fillStyle = brilho;
    c.fillRect(cx - r * 1.7, cy - r * 1.7, r * 3.4, r * 3.4);
    if (b.foto) {
        c.save();
        c.beginPath();
        c.arc(cx, cy, r, 0, Math.PI * 2);
        c.clip();
        await foto(c, b.foto, cx, cy, r * (1.25 - 0.25 * suavizar(p)));
        c.restore();
    }
    c.beginPath();
    c.arc(cx, cy, r, 0, Math.PI * 2);
    c.lineWidth = 8;
    c.strokeStyle = cor('--rv-atencao');
    c.stroke();
}

// O craque: a foto grande à esquerda, o nome e a posição/nota à direita, e os números embaixo
// Com o campo e o radar (b.radar): a foto fica menor (cabeçalho de 250) e os dois painéis vão embaixo dos números
const CRAQUE_TOPO = 320, CRAQUE_TOPO_COMPACTO = 250, CRAQUE_BARRAS_H = 210;
function temPerfil(b) { return b.tipo === 'craque' && (b.radar || []).length > 0; }

async function retroCraque(c, b, y, gradeH, soFixo = false) {
    const perfil = temPerfil(b);
    const topo = perfil ? CRAQUE_TOPO_COMPACTO : CRAQUE_TOPO;
    const r = perfil ? 112 : 150, cx = M + r + 10, cy = y + (perfil ? 122 : 160);
    // No vídeo (soFixo) a foto e o radar são peças animadas (fotoDoCraque e o radar crescendo): ficam fora da camada
    if (!soFixo) {
        const brilho = c.createRadialGradient(cx, cy, r * 0.6, cx, cy, r * 1.5);
        brilho.addColorStop(0, hexComAlfa(cor('--rv-destaque'), 0.35));
        brilho.addColorStop(1, hexComAlfa(cor('--rv-destaque'), 0));
        c.fillStyle = brilho;
        c.fillRect(cx - r * 1.6, cy - r * 1.6, r * 3.2, r * 3.2);
        if (b.foto) await foto(c, b.foto, cx, cy, r);
        c.beginPath();
        c.arc(cx, cy, r, 0, Math.PI * 2);
        c.lineWidth = 8;
        c.strokeStyle = cor('--rv-atencao');
        c.stroke();
    }

    const tx = cx + r + 44, max = L - M - tx;
    escrever(c, (b.valor || '').toUpperCase(), tx, cy + 10, { fonte: '700 84px "Barlow Condensed"', cor: cor('--rv-texto'), max });
    if (b.rotulo) {
        espacar(c, 2);
        escrever(c, b.rotulo.toUpperCase(), tx, cy + 62, { fonte: '700 34px "Barlow Condensed"', cor: cor('--rv-destaque'), max });
        espacar(c, 0);
    }
    if (!soFixo) retroGrade(c, b.itens || [], b.colunas || 3, M, y + topo + 24, L - 2 * M, gradeH, true);

    if (perfil) {
        const n = Math.ceil((b.itens || []).length / (b.colunas || 3));
        const yp = y + topo + 24 + n * gradeH + (n - 1) * 14 + 24;
        const w = (L - 2 * M - 24) / 2, h = b.alturaPerfil || 360;
        painel(c, M, yp, w, h);
        campoDePosicoes(c, b.posicoes || [], M, yp, w, h);
        if (!soFixo) {
            painel(c, M + w + 24, yp, w, h);
            radar(c, b.radar || [], M + w + 24, yp, w, h);
        }
        if (!soFixo && (b.barras || []).length) barrasDeGols(c, b.barras, b.rotulo2 || '', M, yp + h + 24, L - 2 * M, CRAQUE_BARRAS_H);
    }
}

// Os gols no tempo (mês a mês ou jogo a jogo) em barras: o número em cima de cada barra e o mês embaixo
function barrasDeGols(c, barras, titulo, x, y, w, h, p = 1) {
    painel(c, x, y, w, h);
    espacar(c, 2);
    escrever(c, titulo.toUpperCase(), x + 26, y + 42, { fonte: '700 26px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: w - 52 });
    espacar(c, 0);
    const valores = barras.map(b => parseInt(b.valor, 10) || 0);
    const max = Math.max(1, ...valores);
    const n = barras.length, area = w - 52, passo = area / n, larg = Math.min(56, passo * 0.62);
    const base = y + h - 40, alto = h - 40 - 62 - 30;
    barras.forEach((b, i) => {
        const v = valores[i], bx = x + 26 + passo * i + (passo - larg) / 2;
        const bh = v > 0 ? Math.max(6, alto * v / max) * p : 3;
        if (bh > 1) retangulo(c, bx, base - bh, larg, bh, Math.min(8, larg / 3, bh / 2), v === max && v > 0 ? cor('--rv-atencao') : cor('--rv-destaque'));
        if (v > 0 && p > 0.15) escrever(c, String(Math.round(v * p)), bx + larg / 2, base - bh - 8, { fonte: '700 26px "Barlow Condensed"', cor: cor('--rv-texto'), max: passo, alinhar: 'center' });
        escrever(c, b.rotulo || '', bx + larg / 2, base + 30, { fonte: `600 ${n > 12 ? 16 : 20}px "Barlow"`, cor: cor('--rv-texto-suave'), max: passo, alinhar: 'center' });
    });
}

// As linhas: foto(s) com o ícone no canto, a categoria, o nome e o número à direita
async function retroLinhas(c, linhas, y0, h) {
    for (const [i, l] of linhas.entries())
        await retroLinha(c, l, M, y0 + i * (h + RETRO_LINHA_ESPACO), L - 2 * M, h);
}

// Os quadradinhos em colunas ("mini"): as mesmas linhas, em cartões menores lado a lado
async function retroMini(c, linhas, colunas, y0, h) {
    const espaco = 14, w = (L - 2 * M - espaco * (colunas - 1)) / colunas;
    for (const [i, l] of linhas.entries())
        await retroLinha(c, l, M + (i % colunas) * (w + espaco), y0 + Math.floor(i / colunas) * (h + RETRO_LINHA_ESPACO), w, h);
}

async function retroLinha(c, l, x, y, w, h) {
    painel(c, x, y, w, h, 24);
    const estreito = w < 700;   // o cartão menor da grade "mini"
    const ruim = !!l.ruim;
    const corCat = ruim ? '#FF7B7F' : cor('--rv-destaque');
    const r = Math.round(h * (estreito ? 0.3 : 0.36)), cy = y + h / 2;
    let px = x + (estreito ? 14 : 18);

    if (l.posicao) {
        escrever(c, l.posicao, px + (estreito ? 10 : 16), cy + (estreito ? 15 : 22), { fonte: `700 ${estreito ? 42 : 60}px "Barlow Condensed"`, cor: l.corPosicao || cor('--rv-texto'), max: 40, alinhar: 'center' });
        px += estreito ? 28 : 44;
    }

    const fotos = l.fotos || [];
    let fimFotos;
    if (fotos.length === 0) {
        // Sem atleta: o ícone no lugar da foto
        const lado = r * 2;
        retangulo(c, px, cy - r, lado, lado, 18, hexComAlfa(cor('--rv-destaque'), 0.12), null);
        await retroIcone(c, l, px + r, cy, r * 0.82);
        fimFotos = px + lado;
    } else {
        // Várias fotos (os que fizeram o mesmo lance): uma por cima da outra; as que não cabem viram "+N"
        const centros = [];
        const mostrar = l.contra ? fotos.slice(0, 2) : fotos.slice(0, estreito ? 3 : 4);
        const sobra = fotos.length - mostrar.length;
        if (mostrar.length === 1) centros.push(px + r);
        else if (l.contra) centros.push(px + r, px + r * 3 + 40);
        else { const passo = mostrar.length === 2 ? r * 1.45 : r * 1.2; mostrar.forEach((_, j) => centros.push(px + r + j * passo)); }
        for (const [j, v] of mostrar.entries()) {
            const cx = centros[j];
            bolinha(c, cx, cy, r + 5, cor('--rv-fundo'));
            await foto(c, v, cx, cy, r);
            c.beginPath();
            c.arc(cx, cy, r, 0, Math.PI * 2);
            c.lineWidth = 4;
            c.strokeStyle = ruim ? cor('--rv-negativo') : cor('--rv-destaque');
            c.stroke();
        }
        if (l.contra && fotos.length > 1)
            escrever(c, 'x', px + r * 2 + 20, cy + 12, { fonte: '700 36px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: 40, alinhar: 'center' });
        if (sobra > 0) {
            const sx = centros[centros.length - 1] + r * 1.2;
            bolinha(c, sx, cy, r * 0.7 + 4, cor('--rv-fundo'));
            bolinha(c, sx, cy, r * 0.7, '#173A2C');
            escrever(c, `+${sobra}`, sx, cy + r * 0.25, { fonte: `700 ${Math.round(r * 0.7)}px "Barlow Condensed"`, cor: cor('--rv-texto'), max: r * 1.3, alinhar: 'center' });
            centros.push(sx + r * 0.7 - r);
        }
        // O ícone no canto da última foto
        const ultimo = centros[mostrar.length - 1];
        if (l.lance || l.medalha || l.voto) {
            const br = Math.round(r * 0.42), bx = ultimo + r * 0.74, by = cy + r * 0.7;
            bolinha(c, bx, by, br + 3, cor('--rv-fundo'));
            bolinha(c, bx, by, br, '#0E1A15');
            await retroIcone(c, l, bx, by, br * 0.78);
        }
        fimFotos = centros[centros.length - 1] + r;
    }

    // O número à direita
    const vx = x + w - (estreito ? 18 : 26);
    const fonteValor = `700 ${Math.round(h * (estreito ? 0.4 : 0.5))}px "Barlow Condensed"`, maxValor = estreito ? w * 0.3 : 240;
    c.font = fonteValor;
    const larguraValor = l.valor ? Math.max(c.measureText(l.valor).width, estreito ? 40 : 80) : 0;
    const confronto = /^(\d+)-(\d+)$/.exec(l.valor || '');
    if (confronto && confronto[1] !== confronto[2]) {
        // O placar de um confronto ("16-6"): o maior em verde, o menor em vermelho
        const [a, b] = [confronto[1], confronto[2]];
        const [corA, corB] = +a > +b ? [cor('--rv-destaque'), '#E5484D'] : ['#E5484D', cor('--rv-destaque')];
        const yv = cy + (l.unidade ? h * 0.1 : h * 0.18);
        c.font = fonteValor;
        const wb = c.measureText(b).width, wt = c.measureText('-').width;
        escrever(c, b, vx, yv, { fonte: fonteValor, cor: corB, max: maxValor, alinhar: 'right' });
        escrever(c, '-', vx - wb, yv, { fonte: fonteValor, cor: cor('--rv-texto-suave'), max: maxValor, alinhar: 'right' });
        escrever(c, a, vx - wb - wt, yv, { fonte: fonteValor, cor: corA, max: maxValor, alinhar: 'right' });
    } else
        escrever(c, l.valor || '', vx, cy + (l.unidade ? h * 0.1 : h * 0.18), { fonte: fonteValor, cor: cor('--rv-texto'), max: maxValor, alinhar: 'right' });
    if (l.unidade && l.valor) escrever(c, l.unidade, vx, cy + h * 0.33, { fonte: `500 ${estreito ? 17 : 22}px "Barlow"`, cor: cor('--rv-texto-suave'), max: estreito ? w * 0.32 : 250, alinhar: 'right' });

    // A categoria e o nome
    const tx = fimFotos + (estreito ? 16 : 26), max = vx - Math.min(larguraValor, maxValor) - (estreito ? 14 : 24) - tx;
    const temSeq = !!l.sequencia;
    const topo = temSeq ? cy - h * 0.2 : cy - h * 0.1;
    espacar(c, 2);
    escrever(c, (l.categoria || '').toUpperCase(), tx, topo, { fonte: `700 ${Math.round(Math.min(estreito ? 22 : 28, h * (estreito ? 0.18 : 0.22)))}px "Barlow Condensed"`, cor: corCat, max });
    espacar(c, 0);
    escrever(c, l.nome || '', tx, topo + h * 0.3, { fonte: `600 ${Math.round(Math.min(estreito ? 30 : 40, h * (estreito ? 0.25 : 0.31)))}px "Barlow"`, cor: cor('--rv-texto'), max });
    if (temSeq) {
        const q = Math.round(Math.min(18, h * 0.14)), gap = 4;
        [...l.sequencia].forEach((s, j) => {
            const corQ = s === 'V' ? cor('--rv-destaque') : s === 'D' ? cor('--rv-negativo') : '#5B6B64';
            retangulo(c, tx + j * (q + gap), topo + h * 0.3 + 14, q, q, 4, corQ, null);
        });
    }
}

// O ícone de uma linha: o desenho do lance, a medalha (pintada de verde) ou o cartão da votação
async function retroIcone(c, l, cx, cy, raio) {
    const lado = raio * 2;
    if (l.voto) {
        const [claro, meio, escuro] = CORES_VOTO[l.voto] || ['#FFE7A0', '#E8C26A', '#9C7426'];
        const w = lado * 0.72, h = w * 124 / 92;
        c.save();
        c.translate(cx, cy);
        c.rotate(-8 * Math.PI / 180);
        const g = c.createLinearGradient(-w / 2, -h / 2, w / 2, h / 2);
        g.addColorStop(0, claro); g.addColorStop(0.5, meio); g.addColorStop(1, escuro);
        retangulo(c, -w / 2, -h / 2, w, h, w * 0.14, g, null);
        const desenho = await imagem(`img/votacao/${l.voto}.webp`);
        if (desenho) c.drawImage(desenho, -w * 0.4, -w * 0.4, w * 0.8, w * 0.8);
        c.restore();
    } else if (l.medalha) {
        const desenho = await imagem(`img/medalhas/${l.medalha}.webp`);
        if (desenho) pintado(c, desenho, Math.round(cx - raio), Math.round(cy - raio), Math.round(lado), cor('--rv-destaque'));
    } else if (l.lance === 'amarelo' || l.lance === 'azul' || l.lance === 'vermelho') {
        // O cartão do juiz: um retângulo na cor, inclinado
        const corDoCartao = { amarelo: '#F5C518', azul: '#3B82F6', vermelho: '#E5484D' }[l.lance];
        const h = lado * 0.78, w = h * 0.72;
        c.save();
        c.translate(cx, cy);
        c.rotate(10 * Math.PI / 180);
        retangulo(c, -w / 2, -h / 2, w, h, w * 0.14, corDoCartao, null);
        c.restore();
    } else if (l.lance) {
        const desenho = await imagem(`img/lances/${l.lance}.webp`);
        if (desenho) c.drawImage(desenho, cx - raio, cy - raio, lado, lado);
    }
}

// O placar do ano entre os times: escudo e vitórias do Vermelho, os empates no meio, vitórias e escudo do Amarelo
async function retroDuelo(c, b, y, h) {
    painel(c, M, y, L - 2 * M, h, 26);
    const [ev, ea] = await Promise.all([imagem('img/time-vermelho.png'), imagem('img/time-amarelo.png')]);
    const lado = h - 50, meio = y + h / 2;
    if (ev) c.drawImage(ev, M + 28, meio - lado / 2, lado, lado);
    if (ea) c.drawImage(ea, L - M - 28 - lado, meio - lado / 2, lado, lado);
    const numero = (texto, x, alinhar, corDoNumero) => {
        escrever(c, String(texto), x, meio + 30, { fonte: '700 120px "Barlow Condensed"', cor: corDoNumero, max: 200, alinhar });
        espacar(c, 2);
        escrever(c, 'VITÓRIAS', x, meio + 62, { fonte: '600 22px "Barlow"', cor: cor('--rv-texto-suave'), max: 200, alinhar });
        espacar(c, 0);
    };
    numero(b.golsA, M + 28 + lado + 22, 'left', cor('--rv-texto'));
    numero(b.golsB, L - M - 28 - lado - 22, 'right', cor('--rv-atencao'));
    escrever(c, b.valor || '0', L / 2, meio + 14, { fonte: '700 64px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: 160, alinhar: 'center' });
    espacar(c, 2);
    escrever(c, (b.rotulo || '').toUpperCase(), L / 2, meio + 50, { fonte: '600 22px "Barlow"', cor: cor('--rv-texto-suave'), max: 200, alinhar: 'center' });
    espacar(c, 0);
}

// O calendário: um quadro por mês (ou ano) na cor de quem ganhou, com o escudo, as vitórias V - E - A,
// a barrinha da proporção e os gols de cada time
async function retroCalendario(c, meses, colunas, y0, h) {
    const espaco = 14, largura = L - 2 * M;
    const w = (largura - espaco * (colunas - 1)) / colunas;
    const [ev, ea] = await Promise.all([imagem('img/time-vermelho.png'), imagem('img/time-amarelo.png')]);
    const CORES = { V: cor('--rv-negativo'), A: cor('--rv-atencao'), E: '#5B6B64' };
    const fonte = Math.round(Math.min(h * 0.3, w * 0.16));
    const pad = Math.round(Math.min(w, h) * 0.1), nomeF = Math.round(h * 0.2);
    const nomeY = y0 => y0 + 8 + pad + nomeF * 0.8;
    for (const [i, m] of meses.entries()) {
        const x = M + (i % colunas) * (w + espaco), y = y0 + Math.floor(i / colunas) * (h + espaco);
        const vazio = !m.vencedor;
        c.save();
        if (vazio) c.globalAlpha = 0.45;
        painel(c, x, y, w, h, 20);
        if (!vazio) {
            const corDoMes = CORES[m.vencedor];
            c.save();
            c.beginPath();
            c.roundRect(x, y, w, h, 20);
            c.clip();
            if (m.vencedor !== 'E') {
                const tinta = c.createLinearGradient(0, y, 0, y + h * 0.8);
                tinta.addColorStop(0, hexComAlfa(corDoMes, 0.26));
                tinta.addColorStop(1, hexComAlfa(corDoMes, 0));
                c.fillStyle = tinta;
                c.fillRect(x, y, w, h);
            }
            c.fillStyle = corDoMes;
            c.fillRect(x, y, w, 8);
            c.restore();
        }
        espacar(c, 1);
        escrever(c, (m.nome || '').toUpperCase(), x + pad, nomeY(y), { fonte: `700 ${nomeF}px "Barlow Condensed"`, cor: cor('--rv-texto'), max: w * 0.6 });
        espacar(c, 0);
        if (vazio) {
            escrever(c, 'sem jogos', x + pad, y + h - pad * 0.8, { fonte: `500 ${Math.round(h * 0.13)}px "Barlow"`, cor: cor('--rv-texto-suave'), max: w - 2 * pad });
            c.restore();
            continue;
        }
        // O escudo de quem ganhou (empate: "=")
        const esc = Math.round(h * 0.24), ex = x + w - pad - esc, ey = y + 8 + pad * 0.6;
        if (m.vencedor === 'V' && ev) c.drawImage(ev, ex, ey, esc, esc);
        else if (m.vencedor === 'A' && ea) c.drawImage(ea, ex, ey, esc, esc);
        else escrever(c, '=', ex + esc / 2, ey + esc * 0.8, { fonte: `700 ${esc}px "Barlow Condensed"`, cor: cor('--rv-texto-suave'), max: esc, alinhar: 'center' });

        // V - E - A, cada número na cor do time
        let tx = x + pad;
        const linha = nomeY(y) + fonte + 4;
        const pedacos = [[m.vermelho, '#FF6B70'], ['-', '#5B6B64'], [m.empates, '#9AA8A2'], ['-', '#5B6B64'], [m.amarelo, cor('--rv-atencao')]];
        for (const [t, corT] of pedacos) {
            const sep = t === '-';
            const f = sep ? `700 ${Math.round(fonte * 0.6)}px "Barlow Condensed"` : `700 ${fonte}px "Barlow Condensed"`;
            c.font = f;
            escrever(c, String(t), tx, linha, { fonte: f, cor: corT, max: w });
            tx += c.measureText(String(t)).width + fonte * 0.16;
        }

        // A barrinha da proporção
        const total = m.vermelho + m.empates + m.amarelo || 1;
        const bw = w - 2 * pad, by = linha + h * 0.07, bh = 8;
        let bx = x + pad;
        for (const [n, corB] of [[m.vermelho, CORES.V], [m.empates, CORES.E], [m.amarelo, CORES.A]]) {
            if (!n) continue;
            const pw = bw * n / total;
            retangulo(c, bx, by, Math.max(4, pw - 3), bh, 4, corB, null);
            bx += pw;
        }
        escrever(c, `${m.golsVermelho} x ${m.golsAmarelo} gols`, x + pad, y + h - pad * 0.8, { fonte: `600 ${Math.round(h * 0.12)}px "Barlow"`, cor: cor('--rv-texto-suave'), max: bw });
        c.restore();
    }
}

// A tabela compacta (artilharia e cartões completos): até 15 por coluna, a 1ª coluna inteira antes da 2ª.
// Cada linha: a colocação, a foto, o nome com uma linha pequena embaixo e o número; nos cartões, um
// cartãozinho na cor com o número de cada tipo antes do total.
const TABELA_H = 60, TABELA_ESPACO = 8;

async function retroTabela(c, linhas, colunas, y0, h) {
    const espaco = 14, w = (L - 2 * M - espaco * (colunas - 1)) / colunas;
    const porColuna = Math.ceil(linhas.length / colunas);
    for (const [i, l] of linhas.entries()) {
        const col = Math.floor(i / porColuna), lin = i % porColuna;
        await retroLinhaDaTabela(c, l, M + col * (w + espaco), y0 + lin * (h + TABELA_ESPACO), w, h);
    }
}

async function retroLinhaDaTabela(c, l, x, y, w, h) {
    painel(c, x, y, w, h, 14);
    const k = Math.min(1.45, h / TABELA_H);   // tudo cresce junto com a linha
    const px = v => Math.round(v * k);
    const cy = y + h / 2;
    escrever(c, l.posicao || '', x + px(30), cy + px(12), { fonte: `700 ${px(34)}px "Barlow Condensed"`, cor: l.corPosicao || cor('--rv-texto-suave'), max: px(44), alinhar: 'center' });

    const r = px(22), fx = x + px(58) + r;
    const v = (l.fotos || [])[0];
    if (v) {
        bolinha(c, fx, cy, r + 3, cor('--rv-fundo'));
        await foto(c, v, fx, cy, r);
        c.beginPath();
        c.arc(fx, cy, r, 0, Math.PI * 2);
        c.lineWidth = 3;
        c.strokeStyle = l.ruim ? cor('--rv-negativo') : cor('--rv-destaque');
        c.stroke();
    }

    // O total à direita
    let dx = x + w - px(18);
    const fonteTotal = `700 ${px(38)}px "Barlow Condensed"`;
    escrever(c, l.valor || '', dx, cy + px(13), { fonte: fonteTotal, cor: cor('--rv-texto'), max: px(90), alinhar: 'right' });
    c.font = fonteTotal;
    dx -= Math.max(c.measureText(l.valor || '').width, px(30)) + px(14);

    // O nome e, embaixo, os cartõezinhos de cada tipo (nos cartões) e a linha pequena
    const tx = fx + r + px(14), max = dx - tx - 6;
    escrever(c, l.nome || '', tx, cy - px(2), { fonte: `600 ${px(25)}px "Barlow"`, cor: cor('--rv-texto'), max });
    let sx = tx;
    for (const p of l.contagens || []) {
        const cw = px(11), ch = px(15), fonte = `700 ${px(19)}px "Barlow Condensed"`;
        retangulo(c, sx, cy + px(20) - ch + px(1), cw, ch, 2, p.cor, null);
        c.font = fonte;
        escrever(c, String(p.valor), sx + cw + px(4), cy + px(20), { fonte, cor: cor('--rv-texto'), max: px(40) });
        sx += cw + px(4) + c.measureText(String(p.valor)).width + px(10);
    }
    if (l.categoria) escrever(c, (sx > tx ? '· ' : '') + l.categoria, sx, cy + px(20), { fonte: `500 ${px(17)}px "Barlow"`, cor: cor('--rv-texto-suave'), max: Math.max(10, dx - sx - 6) });
}

// ---------------- O vídeo da corrida da artilharia (14/12/2026) ----------------
// Os gols somados jogo a jogo (Models/CorridaDaArtilharia.cs): as barras dos 10 primeiros andam e trocam de lugar.
// Grava o próprio canvas (MediaRecorder): MP4 onde o navegador grava MP4 (Chrome novo, Safari), senão WebM.
// O vídeo fica guardado aqui para o "Enviar vídeo" / "Salvar vídeo" (enviarVideo).
let videoPronto = null;   // { blob, url, arquivo, tipo }

// 24 quadros por jogo (0,8 s): dá para ler quem passou quem. 2 s de abertura (o apito inicial) e 4 s no fim (o apito final)
const CORRIDA_FPS = 30, CORRIDA_QUADROS_POR_JOGO = 24, CORRIDA_INICIO = 60, CORRIDA_FIM = 120, CORRIDA_NA_TELA = 10;

function tipoDoVideo(comAudio) {
    const tipos = [
        ...(comAudio ? ['video/mp4;codecs=avc1.42E01E,mp4a.40.2', 'video/webm;codecs=vp9,opus', 'video/webm;codecs=vp8,opus'] : []),
        'video/mp4;codecs=avc1.42E01E', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm;codecs=vp8', 'video/webm'];
    return tipos.find(t => window.MediaRecorder && MediaRecorder.isTypeSupported(t)) || null;
}

// ---- O som do vídeo: tudo sintetizado aqui (sem arquivo de música, sem direito autoral) ----
// O apito do árbitro: um assobio agudo (~2,8 kHz) com o "trinado" da bolinha dentro do apito e um pouco de sopro.
function apito(ctx, saida, ruido, t, dur, volume = 0.55) {
    const g = ctx.createGain();
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(volume, t + 0.03);
    g.gain.setValueAtTime(volume, t + dur - 0.07);
    g.gain.linearRampToValueAtTime(0, t + dur);
    g.connect(saida);

    // O trinado: a bolinha girando muda a altura e o volume ~30 vezes por segundo
    const lfo = ctx.createOscillator();
    lfo.type = 'triangle';
    lfo.frequency.setValueAtTime(26, t);
    lfo.frequency.linearRampToValueAtTime(31, t + dur);
    const profAltura = ctx.createGain();
    profAltura.gain.value = 170;
    lfo.connect(profAltura);
    const trinado = ctx.createGain();
    trinado.gain.value = 0.65;
    const profVolume = ctx.createGain();
    profVolume.gain.value = 0.35;
    lfo.connect(profVolume);
    profVolume.connect(trinado.gain);
    trinado.connect(g);

    for (const [mult, vol] of [[1, 1], [2, 0.18], [3, 0.05]]) {
        const o = ctx.createOscillator();
        o.type = 'sine';
        o.frequency.setValueAtTime(2550 * mult, t);
        o.frequency.exponentialRampToValueAtTime(2800 * mult, t + 0.06);
        const m = ctx.createGain();
        m.gain.value = mult;
        profAltura.connect(m);
        m.connect(o.frequency);
        const v = ctx.createGain();
        v.gain.value = vol;
        o.connect(v);
        v.connect(trinado);
        o.start(t);
        o.stop(t + dur + 0.05);
    }
    // O sopro: ruído só em volta da nota
    const n = ctx.createBufferSource();
    n.buffer = ruido;
    n.loop = true;
    const filtro = ctx.createBiquadFilter();
    filtro.type = 'bandpass';
    filtro.frequency.value = 2800;
    filtro.Q.value = 6;
    const vn = ctx.createGain();
    vn.gain.value = 0.22;
    n.connect(filtro);
    filtro.connect(vn);
    vn.connect(g);
    n.start(t, Math.random());
    n.stop(t + dur + 0.05);
    lfo.start(t);
    lfo.stop(t + dur + 0.05);
}

// A música: uma batida animada de estádio (124 bpm, Lá menor: Am F C G), bumbo, palmas, chimbal, baixo, acordes e um arpejo.
function musica(ctx, saida, ruido, inicio, fim) {
    const bpm = 124, tempo = 60 / bpm, f = m => 440 * Math.pow(2, (m - 69) / 12);
    const acordes = [[45, [69, 72, 76]], [41, [65, 69, 72]], [48, [64, 67, 72]], [43, [62, 67, 71]]];
    const mix = ctx.createGain();
    mix.gain.setValueAtTime(0, inicio);
    mix.gain.linearRampToValueAtTime(1, inicio + 0.6);
    mix.gain.setValueAtTime(1, fim - 1.2);
    mix.gain.linearRampToValueAtTime(0, fim);
    mix.connect(saida);

    const nota = (tipo, freq, t, dur, vol, corte) => {
        const o = ctx.createOscillator();
        o.type = tipo;
        o.frequency.value = freq;
        const g = ctx.createGain();
        g.gain.setValueAtTime(0, t);
        g.gain.linearRampToValueAtTime(vol, t + 0.01);
        g.gain.exponentialRampToValueAtTime(0.0008, t + dur);
        let ultimo = o;
        if (corte) {
            const lp = ctx.createBiquadFilter();
            lp.type = 'lowpass';
            lp.frequency.value = corte;
            o.connect(lp);
            ultimo = lp;
        }
        ultimo.connect(g);
        g.connect(mix);
        o.start(t);
        o.stop(t + dur + 0.02);
    };
    const batida = (t, freqFiltro, tipoFiltro, dur, vol) => {
        const n = ctx.createBufferSource();
        n.buffer = ruido;
        const fl = ctx.createBiquadFilter();
        fl.type = tipoFiltro;
        fl.frequency.value = freqFiltro;
        const g = ctx.createGain();
        g.gain.setValueAtTime(vol, t);
        g.gain.exponentialRampToValueAtTime(0.0008, t + dur);
        n.connect(fl);
        fl.connect(g);
        g.connect(mix);
        n.start(t, Math.random() * 0.5);
        n.stop(t + dur + 0.02);
    };
    const bumbo = t => {
        const o = ctx.createOscillator();
        o.frequency.setValueAtTime(150, t);
        o.frequency.exponentialRampToValueAtTime(42, t + 0.18);
        const g = ctx.createGain();
        g.gain.setValueAtTime(0.9, t);
        g.gain.exponentialRampToValueAtTime(0.001, t + 0.3);
        o.connect(g);
        g.connect(mix);
        o.start(t);
        o.stop(t + 0.32);
    };

    for (let b = 0, t = inicio; t < fim; b++, t = inicio + b * tempo) {
        const compasso = Math.floor(b / 4), batidaNoCompasso = b % 4;
        const [baixo, tons] = acordes[compasso % 4];
        const comeco = compasso < 2;                     // os 2 primeiros compassos sem bumbo: a música "entra"
        if (!comeco) bumbo(t);
        if (batidaNoCompasso === 1 || batidaNoCompasso === 3) batida(t, 1500, 'bandpass', 0.16, comeco ? 0.45 : 0.5);
        batida(t + tempo / 2, 8000, 'highpass', 0.05, 0.18);
        // O baixo no contratempo (o "pulo" da batida)
        nota('sawtooth', f(baixo), t + tempo / 2, tempo * 0.45, 0.32, 600);
        if (!comeco) nota('sawtooth', f(baixo), t + tempo * 0.75, tempo * 0.2, 0.2, 600);
        // Os acordes na cabeça do compasso
        if (batidaNoCompasso === 0) for (const m of tons) nota('sawtooth', f(m - 12), t, tempo * 3.6, 0.05, 1800);
        // O arpejo em semicolcheias
        if (!comeco) for (let s = 0; s < 4; s++) {
            const m = tons[(batidaNoCompasso * 4 + s) % 3] + (s === 3 ? 12 : 0);
            nota('square', f(m), t + s * tempo / 4, tempo / 4 * 0.9, 0.035, 3200);
        }
    }
}

// Tudo junto, renderizado antes (OfflineAudioContext): apito inicial, música durante a corrida, três apitos no fim.
async function somDaCorrida(taxa, duracao, fimDaCorrida, inicioMusica = MUSICA_INICIO) {
    const ctx = new OfflineAudioContext(2, Math.ceil(taxa * duracao), taxa);
    const ruido = ctx.createBuffer(1, taxa, taxa);
    const d = ruido.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;

    const comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -14;
    comp.ratio.value = 4;
    comp.connect(ctx.destination);
    const geral = ctx.createGain();
    geral.gain.value = 0.8;
    geral.connect(comp);

    // A música baixa enquanto o apito toca
    const fundoMusical = ctx.createGain();
    fundoMusical.gain.value = 1;
    fundoMusical.connect(geral);
    const fimApitos = fimDaCorrida + 0.35;
    musica(ctx, fundoMusical, ruido, inicioMusica, fimApitos + 0.6);
    fundoMusical.gain.setValueAtTime(1, fimApitos - 0.1);
    fundoMusical.gain.linearRampToValueAtTime(0.3, fimApitos + 0.05);

    // Início: um apito longo. Fim: dois curtos e um longo
    apito(ctx, geral, ruido, 0.3, 1.0);
    apito(ctx, geral, ruido, fimApitos, 0.32);
    apito(ctx, geral, ruido, fimApitos + 0.55, 0.32);
    apito(ctx, geral, ruido, fimApitos + 1.1, 1.35);
    return await ctx.startRendering();
}

// O AudioContext nasce aqui, ainda perto do toque no botão (o Safari só deixa tocar som depois de um toque). null = sem som
async function abrirAudio() {
    try {
        const audio = new (window.AudioContext || window.webkitAudioContext)();
        if (audio.state !== 'running') await Promise.race([audio.resume(), new Promise(ok => setTimeout(ok, 800))]);
        if (audio.state === 'running' && audio.createMediaStreamDestination) return audio;
        audio.close?.();
    } catch { }
    return null;
}

// O fundo, o cabeçalho e a foto de cada um da corrida, prontos (desenhar a foto em cada quadro é lento)
async function prepararCorrida(dados) {
    const base = document.createElement('canvas');
    base.width = L; base.height = A;
    const cb = base.getContext('2d');
    await fundo(cb);
    await cabecalho(cb, { titulo: dados.titulo, grupo: 'A corrida da artilharia', subtitulo: dados.subtitulo });
    await rodape(cb);
    // A foto vai na ponta da barra (anda com ela): grande o bastante para reconhecer o jogador
    const R = 42;
    const avatares = [];
    for (const a of dados.atletas) {
        const t = document.createElement('canvas');
        t.width = t.height = R * 2;
        await foto(t.getContext('2d'), a.foto, R, R, R);
        avatares.push(t);
    }
    // ys: a altura de cada barra na tela (anda devagar até o lugar novo)
    return { base, avatares, R, ys: new Array(dados.atletas.length).fill(null) };
}

// Um quadro da corrida: k = em que jogo está (1,5 = no meio do caminho do 2º para o 3º)
function corridaNoJogo(c, dados, corrida, k) {
    const passos = dados.passos;
    k = Math.max(0, k);
    const i = Math.min(passos.length - 1, Math.floor(k));
    const f = i >= passos.length - 1 ? 0 : k - i;
    const suave = f * f * (3 - 2 * f);
    const proximo = passos[Math.min(i + 1, passos.length - 1)];
    const valores = passos[i].gols.map((g, a) => g + (proximo.gols[a] - g) * suave);
    const rotulo = f > 0.5 && i + 1 < passos.length ? proximo.rotulo : passos[i].rotulo;
    quadroDaCorrida(c, corrida.base, dados, corrida.avatares, valores, corrida.ys, rotulo, corrida.R);
}

// Grava a tela: quadro(segundos) desenha cada quadro; som = o AudioBuffer (ou null, vídeo sem som).
// O relógio é o do som (imagem e som andam juntos); sem som, o do navegador. Devolve o link do vídeo (blob:).
async function gravarTela(tela, duracao, quadro, audio, som, progresso, nome) {
    let tipo = tipoDoVideo(!!(audio && som));
    if (!tipo) return null;
    await quadro(0);
    const fluxo = tela.captureStream(CORRIDA_FPS);
    let fonte = null;
    if (audio && som) {
        const destino = audio.createMediaStreamDestination();
        fonte = audio.createBufferSource();
        fonte.buffer = som;
        fonte.connect(destino);
        for (const faixa of destino.stream.getAudioTracks()) fluxo.addTrack(faixa);
    }
    let gravador;
    try { gravador = new MediaRecorder(fluxo, { mimeType: tipo, videoBitsPerSecond: 6_000_000, audioBitsPerSecond: 128_000 }); }
    catch { gravador = new MediaRecorder(fluxo); tipo = gravador.mimeType || tipo; }
    const pedacos = [];
    gravador.ondataavailable = e => { if (e.data && e.data.size) pedacos.push(e.data); };
    const parou = new Promise(ok => { gravador.onstop = ok; });
    gravador.start(1000);

    const espera = ms => new Promise(ok => setTimeout(ok, ms));
    let relogio;
    if (fonte) {
        const t0 = audio.currentTime + 0.05;
        fonte.start(t0);
        relogio = () => audio.currentTime - t0;
    } else {
        const t0 = performance.now();
        relogio = () => (performance.now() - t0) / 1000;
    }

    const total = Math.ceil(duracao * CORRIDA_FPS);
    let ultimo = -1;
    while (true) {
        const q = Math.floor(relogio() * CORRIDA_FPS);
        if (q >= total) break;
        if (q <= ultimo) { await espera(4); continue; }
        ultimo = q;
        await quadro(q / CORRIDA_FPS);
        avisar(progresso, `Gravando o vídeo… ${Math.round(100 * q / total)}%`, q / total);
        await espera(4);
    }
    await espera(150);
    gravador.stop();
    await parou;
    try { fonte?.stop(); } catch { }
    avisar(progresso, '', null);

    if (videoPronto?.url) URL.revokeObjectURL(videoPronto.url);
    const blob = new Blob(pedacos, { type: tipo.split(';')[0] });
    const ext = tipo.startsWith('video/mp4') ? 'mp4' : 'webm';
    videoPronto = { blob, url: URL.createObjectURL(blob), arquivo: `${nome}.${ext}`, tipo: tipo.split(';')[0] };
    return videoPronto.url;
}

// Devolve o link do vídeo (blob:) ou null se o aparelho não grava vídeo. progresso: um elemento para o "Gravando 40%".
export async function gravarCorrida(dados, progresso) {
    if (!window.MediaRecorder || !dados || !(dados.passos || []).length) return null;
    const audio = await abrirAudio();
    if (!tipoDoVideo(!!audio)) { audio?.close?.(); return null; }
    try {
        await carregarFontes();
        const corrida = await prepararCorrida(dados);
        const porJogo = CORRIDA_QUADROS_POR_JOGO / CORRIDA_FPS, inicio = CORRIDA_INICIO / CORRIDA_FPS;
        const fim = inicio + (dados.passos.length - 1) * porJogo;
        const duracao = fim + CORRIDA_FIM / CORRIDA_FPS;
        let som = null;
        if (audio) { try { som = await somDaCorrida(audio.sampleRate, duracao, fim); } catch { som = null; } }

        const tela = document.createElement('canvas');
        tela.width = L; tela.height = A;
        const c = tela.getContext('2d');
        return await gravarTela(tela, duracao, t => corridaNoJogo(c, dados, corrida, (t - inicio) / porJogo),
            audio, som, progresso, 'corrida-da-artilharia');
    } finally { audio?.close?.(); }
}

function quadroDaCorrida(c, base, dados, avatares, valores, ys, rotulo, R) {
    c.drawImage(base, 0, 0);
    const ordem = valores.map((v, a) => ({ a, v })).sort((x, y) => y.v - x.v || dados.atletas[x.a].nome.localeCompare(dados.atletas[y.a].nome));
    const topo = TOPO_CORPO + 120, alturaLinha = (FIM_CORPO - topo - 10) / CORRIDA_NA_TELA;
    const max = Math.max(1, ordem[0]?.v || 0);
    // A colocação à esquerda; a barra; a foto na ponta da barra; os gols depois da foto
    const x0 = M + 34, largura = L - M - x0 - 2 * R - 110;

    // A data do jogo, grande, em cima
    escrever(c, rotulo, L - M, TOPO_CORPO + 70, { fonte: '700 72px "Barlow Condensed"', cor: hexComAlfa(cor('--rv-texto'), 0.85), max: L - 2 * M, alinhar: 'right' });
    escrever(c, 'GOLS SOMADOS JOGO A JOGO', M, TOPO_CORPO + 62, { fonte: '700 30px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: 520 });

    ordem.forEach((o, pos) => {
        const alvo = topo + Math.min(pos, CORRIDA_NA_TELA) * alturaLinha;
        ys[o.a] = ys[o.a] == null ? alvo : ys[o.a] + (alvo - ys[o.a]) * 0.2;
    });
    // De baixo para cima, para quem sobe passar por cima. Só a área dos 10: quem sai some embaixo, sem invadir o rodapé
    c.save();
    c.beginPath();
    c.rect(0, topo - 4, L, CORRIDA_NA_TELA * alturaLinha + 4);
    c.clip();
    for (const o of [...ordem].reverse()) {
        const y = ys[o.a];
        if (y > topo + CORRIDA_NA_TELA * alturaLinha - 4) continue;
        const pos = ordem.indexOf(o);
        const h = alturaLinha * 0.62, cy = y + alturaLinha / 2;
        const w = Math.max(R, largura * o.v / max);
        const corBarra = pos === 0 ? cor('--rv-atencao') : cor('--rv-destaque');
        retangulo(c, x0, cy - h / 2, w + R, h, 12, hexComAlfa(corBarra, pos === 0 ? 1 : 0.85));
        escrever(c, dados.atletas[o.a].nome, x0 + 16, cy + 12, { fonte: '700 34px "Barlow"', cor: '#0B0D0F', max: Math.max(0, w - R - 16) });
        // A foto na ponta, com um aro da cor da barra
        const cx = x0 + w + R * 0.35;
        c.save();
        c.beginPath();
        c.arc(cx, cy, R + 4, 0, Math.PI * 2);
        c.fillStyle = corBarra;
        c.fill();
        c.restore();
        c.drawImage(avatares[o.a], cx - R, cy - R);
        escrever(c, String(Math.round(o.v)), cx + R + 14, cy + 16, { fonte: '700 48px "Barlow Condensed"', cor: cor('--rv-texto'), max: 100 });
        escrever(c, `${pos + 1}º`, M + 22, cy + 10, { fonte: '700 28px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: 44, alinhar: 'right' });
    }
    c.restore();
}

// Devolve "compartilhado", "cancelado" ou "baixado".
export async function enviarVideo(baixar) {
    if (!videoPronto) return 'cancelado';
    if (!baixar) {
        const arquivo = new File([videoPronto.blob], videoPronto.arquivo, { type: videoPronto.tipo });
        if (navigator.canShare && navigator.canShare({ files: [arquivo] })) {
            try {
                await navigator.share({ files: [arquivo] });
                return 'compartilhado';
            } catch (erro) {
                if (erro && erro.name === 'AbortError') return 'cancelado';
            }
        }
    }
    const a = document.createElement('a');
    a.href = videoPronto.url;
    a.download = videoPronto.arquivo;
    document.body.appendChild(a);
    a.click();
    a.remove();
    return 'baixado';
}

// ---------------- O vídeo da retrospectiva (14/12/2026) ----------------
// As cenas (Models/VideoDaRetrospectiva: capa, calendário, corrida, craque, ataque, jogo histórico e seleção) entre uma
// abertura e um encerramento (o mosaico com as fotos de todos e o "fim de jogo"), com a música e os apitos da corrida.
// Na troca de cena passa uma faixa verde na diagonal.
// Cada imagem é desenhada uma vez em camadas; no vídeo, as peças entram uma a uma: os números contam, as barras
// crescem, os quadradinhos acendem e os jogadores entram no campo do goleiro ao ataque.
// As cenas trocam no ritmo da música: cada uma dura um número inteiro de compassos.
const BATIDA = 60 / 124, COMPASSO = 4 * BATIDA, MUSICA_INICIO = 1.45;
const ABERTURA = MUSICA_INICIO + COMPASSO, ENCERRAMENTO = 4;
const COMPASSOS_DA_CENA = { capa: 3, calendario: 2, craque: 3, ataque: 4, historico: 4, goleada: 4, selecao: 3 };
// O mosaico do encerramento: as fotos de todos que jogaram entram em MOSAICO_TEMPO s, antes do "FIM DE JOGO"
const MOSAICO_TEMPO = 1.9;
const BLOCOS_VIVOS = ['numero', 'grade', 'placar', 'perfis'];
// A camada do corpo vai de CAMADA_TOPO até CAMADA_FIM (não a imagem inteira: economiza memória no celular)
const CAMADA_TOPO = 470, CAMADA_FIM = FIM_CORPO + 60;

const limitar = v => Math.max(0, Math.min(1, v));
const suavizar = p => 1 - Math.pow(1 - p, 3);
const comPulo = p => { const k = 1.70158; return 1 + (k + 1) * Math.pow(p - 1, 3) + k * Math.pow(p - 1, 2); };

// Uma tela transparente só com a faixa y0..y1 da imagem (desenha-se nela com as coordenadas da imagem inteira)
function camada(y0, y1) {
    const t = document.createElement('canvas');
    t.width = L; t.height = Math.ceil(y1 - y0);
    t.oy = y0;
    const c = t.getContext('2d');
    c.translate(0, -y0);
    return t;
}

// Um pedaço (x, y, w, h, nas coordenadas da imagem) de uma camada, que entra com um efeito
function regiao(fonte, x, y, w, h, efeito) {
    const oy = fonte.oy || 0;
    const x0 = Math.max(0, Math.floor(x)), y0 = Math.max(oy, Math.floor(y));
    const x1 = Math.min(fonte.width, Math.ceil(x + w)), y1 = Math.min(oy + fonte.height, Math.ceil(y + h));
    return { fonte, sx: x0, sy: y0 - oy, x: x0, y: y0, w: Math.max(1, x1 - x0), h: Math.max(1, y1 - y0), efeito };
}

// "32" vira "16" no meio da contagem; "1,5", "75%" e "2 × 1" também. Texto sem número fica igual
function contar(texto, p) {
    texto = String(texto ?? '');
    if (p >= 1) return texto;
    return texto.replace(/\d+(?:[.,]\d+)?/g, m => {
        const dec = m.match(/[.,](\d+)$/);
        const n = parseFloat(m.replace(',', '.')) * p;
        return dec ? n.toFixed(dec[1].length).replace('.', m.includes(',') ? ',' : '.') : String(Math.round(n));
    });
}

// As peças de um bloco da retrospectiva. peso = quanto do tempo da cena o bloco leva para entrar
function pecasDoBloco(tela, b, y, h, linhaH, gradeH) {
    const R = (x, yy, w, hh, efeito) => regiao(tela, x, yy, w, hh, efeito);
    const ladrilhos = (itens, colunas, x0, y0, largura, hh, centro = false) => {
        const w = (largura - 14 * (colunas - 1)) / colunas;
        return itens.map((it, i) => {
            const x = x0 + (i % colunas) * (w + 14), yy = y0 + Math.floor(i / colunas) * (hh + 14);
            return { x, y: yy, w, h: hh, efeito: 'pop', dur: 1, desenhar: (c, p) => retroGrade(c, [{ ...it, valor: contar(it.valor, p) }], 1, x, yy, w, hh, centro) };
        });
    };
    switch (b.tipo) {
        case 'numero':
            return { peso: 1, itens: [{ x: M, y, w: L - 2 * M, h, efeito: 'subir', dur: 1.3, desenhar: (c, p) => retroNumero(c, { ...b, valor: contar(b.valor, p) }, y, h) }] };
        case 'grade':
            return { peso: 1, itens: ladrilhos(b.itens || [], b.colunas || 2, M, y, L - 2 * M, gradeH) };
        case 'placar': {
            // O placar sobe gol a gol, na ordem de b.golsDoJogo (golsEmOrdem), com "GOL! FULANO" a cada gol
            // O painel entra em 0 x 0; as linhas entram; aí o placar conta (peca.contagem: o prepararCena põe a hora certa)
            // e, a cada gol, a linha de quem marcou acende
            const seq = b.golsDoJogo || [], total = seq.length || (b.golsA || 0) + (b.golsB || 0);
            const peca = { x: M, y, w: L - 2 * M, h, efeito: 'contar', dur: 1, contagem: { dur: Math.min(2.8, 0.8 + 0.25 * total) },
                desenhar: (c, p) => {
                    const ct = peca.contagem, agora = peca.t0 + p * peca.dur;
                    const q = ct.t0 == null ? p : limitar((agora - ct.t0) / ct.dur);
                    const f = total * limitar(q / 0.92), n = Math.floor(f + 1e-9);
                    const feitos = seq.length ? seq.slice(0, n) : [];
                    const ga = seq.length ? feitos.filter(g => g.lado === 'V').length : Math.floor((b.golsA || 0) * q);
                    const gb = seq.length ? n - ga : Math.floor((b.golsB || 0) * q);
                    const ultimo = q < 1 && n > 0 ? feitos[n - 1] : null;
                    const k = ultimo ? Math.max(0, 1 - (f - n) * 1.6) : 0;
                    const rotulo = ultimo ? `GOL! ${ultimo.nome || ''}`.trim() : q >= 1 ? b.rotulo : ' ';
                    if (ultimo) acenderLinha(c, b.blocoDasLinhas, ultimo.linha, Math.max(0.35, k), agora);
                    return retroPlacar(c, { ...b, golsA: ga, golsB: gb, rotulo, destaque: ultimo ? Math.max(0.25, k) : 0,
                        pulo: k, ladoDoGol: ultimo?.lado }, y, h);
                } };
            return { peso: 0.6, itens: [peca] };
        }
        case 'barra':
            return { peso: 0.7, itens: [R(M - 4, y, L - 2 * M + 8, h, 'esquerda')] };
        case 'linhas': {
            const n = (b.linhas || []).length;
            b._y = y; b._h = linhaH;
            b._pecas = (b.linhas || []).map((_, i) => R(M - 6, y + i * (linhaH + RETRO_LINHA_ESPACO) - 6, L - 2 * M + 12, linhaH + 12, 'lado'));
            return { peso: Math.max(1, 0.45 * n), itens: b._pecas };
        }
        case 'mini': {
            const col = b.colunas || 2, w = (L - 2 * M - 14 * (col - 1)) / col;
            return { peso: Math.max(1, 0.3 * (b.linhas || []).length), itens: (b.linhas || []).map((_, i) =>
                R(M + (i % col) * (w + 14) - 6, y + Math.floor(i / col) * (linhaH + RETRO_LINHA_ESPACO) - 6, w + 12, linhaH + 12, 'pop')) };
        }
        case 'tabela': {
            const col = b.colunas || 1, rh = b.alturaDaLinha || TABELA_H, n = Math.ceil((b.linhas || []).length / col);
            return { peso: Math.max(1, 0.2 * n), itens: Array.from({ length: n }, (_, i) => R(M - 4, y + i * (rh + TABELA_ESPACO) - 3, L - 2 * M + 8, rh + 6, 'lado')) };
        }
        case 'duelo':
            return { peso: 1, itens: [R(M - 10, y - 10, L - 2 * M + 20, h + 20, 'pop')] };
        case 'trilha': {
            // Os quadradinhos acendem jogo a jogo; a legenda por último
            const p = porFileiraDaTrilha(b), lado = ladoDaTrilha(b), n = (b.valor || '').length;
            const itens = Array.from({ length: n }, (_, i) => ({ ...R(M + (i % p) * (lado + TRILHA_ESPACO) - 3, y + Math.floor(i / p) * (lado + TRILHA_ESPACO) - 3, lado + 6, lado + 6, 'pop'), dur: 0.3 }));
            const fileiras = Math.ceil(n / p);
            itens.push(R(0, y + fileiras * (lado + TRILHA_ESPACO), L, 40, 'subir'));
            return { peso: 2, itens };
        }
        case 'sequencia': {
            // O dono entra de lado; a linha do tempo se abre da esquerda para a direita
            const tr = trilhoDaSequencia(b, y);
            return { peso: 1.2, itens: [R(M - 6, y - 6, L - 2 * M + 12, (b.cabH || 128) + 12, 'lado'),
                { ...R(0, tr.y - SEQ_DATAS - 6, L, SEQ_DATAS + tr.h + SEQ_EIXO + 12, 'esquerda'), dur: 1.2 }] };
        }
        case 'calendario': {
            // Cada mês acende com um clarão na cor de quem ganhou; no fim, o melhor mês de cada time pulsa
            const col = b.colunas || 3, w = (L - 2 * M - 14 * (col - 1)) / col, meses = b.meses || [];
            const CORES = { V: cor('--rv-negativo'), A: cor('--rv-atencao'), E: '#5B6B64' };
            const canto = i => [M + (i % col) * (w + 14), y + Math.floor(i / col) * (gradeH + 14)];
            const itens = meses.map((m, i) => {
                const [x, yy] = canto(i), r = R(x - 6, yy - 6, w + 12, gradeH + 12, 'pop'), tinta = CORES[m.vencedor];
                return { ...r, desenhar: (c, p) => {
                    c.drawImage(r.fonte, r.sx, r.sy, r.w, r.h, r.x, r.y, r.w, r.h);
                    if (!tinta || p >= 1) return;
                    c.save();
                    c.globalAlpha *= 0.6 * (1 - p);
                    c.fillStyle = tinta;
                    c.beginPath();
                    c.roundRect(x, yy, w, gradeH, 20);
                    c.fill();
                    c.restore();
                } };
            });
            // O melhor mês de cada time (mais vitórias; empate: o saldo), como no quadro de baixo
            const melhor = lado => {
                let i = -1, mv = 0, md = -1e9;
                meses.forEach((m, j) => {
                    if (!m.vencedor) return;
                    const v = lado === 'V' ? m.vermelho : m.amarelo, o = lado === 'V' ? m.amarelo : m.vermelho;
                    if (v > 0 && (v > mv || (v === mv && v - o > md))) { i = j; mv = v; md = v - o; }
                });
                return i;
            };
            const depois = [['V', CORES.V], ['A', CORES.A]].map(([lado, tinta]) => [melhor(lado), tinta]).filter(([i]) => i >= 0)
                .map(([i, tinta]) => {
                    const [x, yy] = canto(i);
                    return { x: x - 20, y: yy - 20, w: w + 40, h: gradeH + 40, efeito: 'contar', dur: 1.3, desenhar: (c, p) => {
                        const k = Math.abs(Math.sin(p * Math.PI * 2)), d = 4 + 6 * k;
                        c.save();
                        c.globalAlpha *= 0.5 + 0.5 * k;
                        c.lineWidth = 6 + 3 * k;
                        c.strokeStyle = tinta;
                        c.beginPath();
                        c.roundRect(x - d, yy - d, w + 2 * d, gradeH + 2 * d, 24);
                        c.stroke();
                        c.restore();
                    } };
                });
            return { peso: 2, itens, depois };
        }
        case 'craque': {
            // A foto e o nome; os números contando; o campo e o radar; as barras crescendo
            const perfil = temPerfil(b), topo = perfil ? CRAQUE_TOPO_COMPACTO : CRAQUE_TOPO;
            const r = perfil ? 112 : 150, cx = M + r + 10, cy = y + (perfil ? 122 : 160);
            const itens = [
                { x: cx - r * 1.7, y: cy - r * 1.7, w: r * 3.4, h: r * 3.4, efeito: 'contar', dur: 4.5, desenhar: (c, p) => fotoDoCraque(c, b, cx, cy, r, p) },
                R(0, y - 60, L, topo + 72, 'subir'),
            ];
            itens.push(...ladrilhos(b.itens || [], b.colunas || 3, M, y + topo + 24, L - 2 * M, gradeH, true));
            if (perfil) {
                const n = Math.ceil((b.itens || []).length / (b.colunas || 3));
                const yp = y + topo + 24 + n * gradeH + (n - 1) * 14 + 24;
                const w = (L - 2 * M - 24) / 2, hp = b.alturaPerfil || 360;
                const xr = M + w + 24;
                itens.push(R(M - 6, yp - 6, w + 12, hp + 12, 'pop'), { x: xr, y: yp, w, h: hp, efeito: 'contar', dur: 1.5, desenhar: (c, p) => {
                    painel(c, xr, yp, w, hp);
                    radar(c, (b.radar || []).map(e => ({ ...e, valor: e.valor == null ? null : Math.round(e.valor * suavizar(p)) })), xr, yp, w, hp);
                } });
                if ((b.barras || []).length) {
                    const yb = yp + hp + 24;
                    itens.push({ x: M, y: yb, w: L - 2 * M, h: CRAQUE_BARRAS_H, efeito: 'fade', dur: 1.4,
                        desenhar: (c, p) => barrasDeGols(c, b.barras, b.rotulo2 || '', M, yb, L - 2 * M, CRAQUE_BARRAS_H, p) });
                }
            }
            return { peso: 3, itens };
        }
        case 'perfis': {
            // Um premiado de cada vez (até o fim da cena: o prepararCena acerta a duração), com a linha dele acesa
            const perfis = b.perfis || [], n = perfis.length;
            if (!n) return { peso: 0, itens: [] };
            const peca = { x: 0, y: y - 10, w: L, h: h + 20, efeito: 'contar', dur: 1, ateOFim: true, desenhar: (c, p) => {
                const i = Math.min(n - 1, Math.floor(p * n)), q = p * n - i, pf = perfis[i], agora = peca.t0 + p * peca.dur;
                const entra = i === 0 ? 1 : limitar(q / 0.14), sai = i === n - 1 ? 1 : limitar((1 - q) / 0.1);
                const nomes = new Set([pf.valor]);
                (b.blocoDasLinhas?.linhas || []).forEach((l, j) => { if (nomes.has(l.nome)) acenderLinha(c, b.blocoDasLinhas, j, entra * sai, agora); });
                c.save();
                c.globalAlpha *= entra * sai;
                c.translate(0, (1 - suavizar(entra)) * 40);
                perfilNoVideo(c, pf, y, limitar(q / 0.5));
                c.restore();
            } };
            return { peso: 0.5, itens: [peca] };
        }
        default:
            return { peso: 0, itens: [] };
    }
}

// Põe as peças no tempo: os blocos um depois do outro (cada um com o tempo do seu peso) e, dentro do bloco,
// as peças escalonadas. Tudo entra nos primeiros ~70% da cena; o resto fica parado para dar tempo de ler.
function agendar(grupos, duracao, inicio = 0.35) {
    const orcamento = Math.max(1, duracao * 0.7 - inicio);
    const soma = grupos.reduce((s, g) => s + g.peso, 0) || 1;
    const pecas = [];
    let t = inicio;
    for (const g of grupos) {
        const dg = orcamento * g.peso / soma, n = g.itens.length;
        const passo = n > 1 ? dg * 0.75 / (n - 1) : 0;
        g.itens.forEach((p, i) => {
            p.t0 = t + i * passo;
            p.dur = p.dur || Math.max(0.3, Math.min(0.7, dg * 0.5));
            pecas.push(p);
        });
        t += dg;
    }
    return pecas;
}

// Os gols do placar em ordem, para o vídeo contar gol a gol com o nome de quem fez. A súmula de papel não guarda a
// ordem dos gols: os dois times sobem juntos (na proporção do placar) e, em cada time, sai um gol de cada artilheiro
// por vez (as linhas com o lance "gol"). Gol sem dono nas linhas (gol contra, quem não coube): só "GOL!".
function golsEmOrdem(placar, blocos) {
    const porLado = { V: [], A: [] };
    for (const b of blocos) (b.linhas || []).forEach((l, idx) => {
        if (l.lance !== 'gol') return;
        const lado = (l.categoria || '').startsWith('Amarelo') ? 'A' : 'V';
        const n = parseInt(l.valor, 10) || 0;
        for (let i = 0; i < n; i++) porLado[lado].push({ nome: primeiroNome(l.nome), vez: i, linha: idx });
    });
    const total = { V: placar.golsA || 0, A: placar.golsB || 0 }, lista = {};
    for (const lado of ['V', 'A']) {
        lista[lado] = porLado[lado].sort((a, b) => a.vez - b.vez).slice(0, total[lado]);
        while (lista[lado].length < total[lado]) lista[lado].push({ nome: null });
    }
    const seq = [];
    let i = 0, j = 0;
    while (i < total.V || j < total.A) {
        if (j >= total.A || (i < total.V && (i + 0.5) / total.V <= (j + 0.5) / total.A)) seq.push({ lado: 'V', ...lista.V[i++] });
        else seq.push({ lado: 'A', ...lista.A[j++] });
    }
    return seq;
}
const primeiroNome = n => String(n || '').trim().split(/\s+/)[0] || null;

// Uma imagem da retrospectiva pronta para o vídeo: o cabeçalho, a linha verde e as peças do corpo
async function prepararCena(k, duracao) {
    const cabeca = camada(SEGURO_TOPO + 20, SEGURO_TOPO + 285);
    await cabecalho(cabeca.getContext('2d'), { ...k, grupo: '' });
    const linhaVerde = camada(SEGURO_TOPO + 262, SEGURO_TOPO + 322);
    escrever(linhaVerde.getContext('2d'), k.grupo || '', M, SEGURO_TOPO + 306, { fonte: '600 38px "Barlow"', cor: cor('--rv-destaque'), max: L - 2 * M });
    const pecaVerde = { ...regiao(linhaVerde, 0, SEGURO_TOPO + 262, L, 60, 'subir') };

    const corpo = camada(CAMADA_TOPO, CAMADA_FIM);
    const cc = corpo.getContext('2d');
    const grupos = [];
    if (k.tipo === 'escalacao') {
        // O campo; os jogadores do goleiro ao ataque; o esquema ("Esquema 4-3-3") por último
        const jogadores = [];
        await corpoEscalacao(cc, k, jogadores);
        grupos.push({ peso: 0.8, itens: [{ ...regiao(corpo, 0, CAMADA_TOPO, L, CAMADA_FIM - CAMADA_TOPO, 'descer'), dur: 0.9 }] });
        jogadores.sort((a, b) => b.faixa - a.faixa);
        grupos.push({ peso: 3, itens: jogadores.map(j => j.peca) });
        // Os 11 em campo: um aro dourado pisca em cada um, do goleiro ao ataque
        grupos.push({ peso: 1.2, itens: jogadores.map(j => ({ x: j.cx - j.raio - 40, y: j.cy - j.raio - 40, w: 2 * j.raio + 80, h: 2 * j.raio + 80,
            efeito: 'contar', dur: 0.7, desenhar: (c, p) => {
                c.save();
                c.globalAlpha *= 1 - p;
                c.lineWidth = 8;
                c.strokeStyle = cor('--rv-atencao');
                c.beginPath();
                c.arc(j.cx, j.cy, j.raio + 6 + 26 * p, 0, Math.PI * 2);
                c.stroke();
                c.restore();
            } })) });
        grupos.push({ peso: 0.6, itens: [{ ...pecaVerde, efeito: 'pop', dur: 0.6 }] });
        return { tipo: 'cartao', cabeca, pecas: agendar(grupos, duracao, 0.3), duracao };
    }
    // Os perfis do "Quem decidiu" (um bloco "perfil" por premiado) viram um bloco só, embaixo das linhas
    const perfis = (k.blocos || []).filter(b => b.tipo === 'perfil');
    if (perfis.length) k = { ...k, blocos: [...k.blocos.filter(b => b.tipo !== 'perfil'), { tipo: 'perfis', perfis }] };
    const blocoDasLinhas = (k.blocos || []).find(b => b.tipo === 'linhas');
    for (const b of (k.blocos || [])) {
        if (b.tipo === 'placar') b.golsDoJogo = golsEmOrdem(b, k.blocos || []);
        if (b.tipo === 'placar' || b.tipo === 'perfis') b.blocoDasLinhas = blocoDasLinhas;
    }
    await corpoRetro(cc, k, grupos);
    // Com os perfis ou o placar contando, as linhas entram mais depressa (para sobrar tempo para eles)
    const rapido = perfis.length || (k.blocos || []).some(b => b.tipo === 'placar');
    const pecas = agendar(grupos.filter(g => g.itens.length), rapido ? duracao * 0.6 : duracao);
    // O placar conta depois que as linhas entraram (a peça fica do começo até o fim da contagem), terminando antes do fim da cena
    for (const p of pecas.filter(x => x.contagem)) {
        const fimDasLinhas = Math.max(p.t0 + 0.5, ...pecas.filter(x => x !== p && !x.contagem).map(x => x.t0 + x.dur));
        p.contagem.t0 = Math.max(p.t0 + 0.4, Math.min(fimDasLinhas + 0.1, duracao - 1.2 - p.contagem.dur));
        p.dur = p.contagem.t0 + p.contagem.dur - p.t0;
    }
    for (const p of pecas.filter(x => x.ateOFim)) { p.t0 = Math.min(p.t0, 0.9); p.dur = Math.max(1, duracao - p.t0 - 0.35); }
    // O placar desenha por último: a linha que ele acende fica por cima das linhas
    pecas.push(...pecas.splice(0, pecas.length).sort((a, b) => !!a.contagem - !!b.contagem));
    pecas.push({ ...pecaVerde, t0: 0.15, dur: 0.45 });
    return { tipo: 'cartao', cabeca, pecas, duracao };
}

// Desenha uma peça no tempo t da cena (alfa = o da cena, para a troca de cena)
async function desenharPeca(c, p, t, alfa) {
    if (t < p.t0) return;
    const bruto = limitar((t - p.t0) / p.dur);
    const e = p.efeito || 'subir';
    if (e === 'contar') {
        c.save();
        c.globalAlpha = alfa * limitar((t - p.t0) / 0.3);
        await p.desenhar(c, bruto);
        c.restore();
        return;
    }
    const s = e === 'pop' ? comPulo(bruto) : suavizar(bruto);
    c.save();
    c.globalAlpha = alfa * limitar(bruto * 1.8);
    if (e === 'subir') c.translate(0, (1 - s) * 50);
    else if (e === 'lado') c.translate((1 - s) * 90, 0);
    else if (e === 'pop') {
        const k = 0.6 + 0.4 * s, cx = p.x + p.w / 2, cy = p.y + p.h / 2;
        c.translate(cx, cy);
        c.scale(k, k);
        c.translate(-cx, -cy);
    } else if (e === 'esquerda') {
        c.globalAlpha = alfa;
        c.beginPath();
        c.rect(p.x, p.y, p.w * s, p.h);
        c.clip();
    } else if (e === 'descer') {
        c.globalAlpha = alfa;
        c.beginPath();
        c.rect(p.x, p.y, p.w, p.h * s);
        c.clip();
    }
    if (p.desenhar) await p.desenhar(c, Math.min(1, suavizar(bruto)));
    else c.drawImage(p.fonte, p.sx, p.sy, p.w, p.h, p.x, p.y, p.w, p.h);
    c.restore();
}

async function cenaNoTempo(c, cena, t) {
    const sai = limitar((cena.duracao - t) / 0.25), entra = limitar(t / 0.3);
    if (cena.tipo === 'corrida') {
        // A corrida: meio segundo parada, os jogos, e 2 s parada no fim para ver quem ganhou
        const jogos = cena.dados.passos.length;
        const k = (t - 0.5) / Math.max(0.5, cena.duracao - 2.5) * (jogos - 1);
        corridaNoJogo(cena.tela.getContext('2d'), cena.dados, cena.corrida, k);
        c.save();
        c.globalAlpha = Math.min(sai, entra);
        c.drawImage(cena.tela, 0, 0);
        c.restore();
        return;
    }
    c.save();
    c.globalAlpha = sai * entra;
    c.drawImage(cena.cabeca, 0, cena.cabeca.oy);
    c.restore();
    for (const p of cena.pecas) await desenharPeca(c, p, t, sai);
}

// A abertura: o logo, "RETROSPECTIVA" e o ano, enquanto toca o apito inicial
function aberturaNoTempo(c, d, t, logo) {
    const sai = limitar((ABERTURA - t) / 0.3);
    const parte = (t0, dur = 0.6) => limitar((t - t0) / dur);
    c.save();
    const pl = parte(0.1, 0.7);
    if (logo && pl > 0) {
        const lado = 220 * (0.5 + 0.5 * comPulo(pl)), cx = L / 2, cy = 640;
        c.globalAlpha = sai * limitar(pl * 2);
        c.save();
        c.beginPath();
        c.roundRect(cx - lado / 2, cy - lado / 2, lado, lado, lado * 0.22);
        c.clip();
        c.drawImage(logo, cx - lado / 2, cy - lado / 2, lado, lado);
        c.restore();
    }
    const pt = parte(0.6);
    c.globalAlpha = sai * pt;
    espacar(c, 10);
    escrever(c, 'RETROSPECTIVA', L / 2, 930 + (1 - suavizar(pt)) * 50, { fonte: '700 120px "Barlow Condensed"', cor: cor('--rv-texto'), max: L - 2 * M, alinhar: 'center' });
    espacar(c, 0);
    const pa = parte(1.0, 0.7);
    if (pa > 0) {
        const k = 0.6 + 0.4 * comPulo(pa);
        c.globalAlpha = sai * limitar(pa * 2);
        c.save();
        c.translate(L / 2, 1130);
        c.scale(k, k);
        escrever(c, d.periodo || '', 0, 110, { fonte: '700 330px "Barlow Condensed"', cor: cor('--rv-destaque'), max: L - 2 * M, alinhar: 'center' });
        c.restore();
    }
    c.globalAlpha = sai * parte(1.6);
    escrever(c, MARCA, L / 2, 1360, { fonte: '600 46px "Barlow Condensed"', cor: cor('--rv-texto-suave'), max: L - 2 * M, alinhar: 'center' });
    c.restore();
}

// As fotos de todos que jogaram (d.mosaico), prontas para o mosaico do encerramento. null = sem ninguém
async function prepararMosaico(fotos, progresso) {
    const n = fotos.length;
    if (!n) return null;
    // A grade cabe entre o topo e o rodapé, com margem dos lados
    const topo = 140, largura = L - 2 * 40, altura = A - SEGURO_FIM - 120 - topo;
    let col = 4;
    while (Math.ceil(n / col) * Math.floor(largura / col) > altura) col++;
    const lado = Math.floor(largura / col), linhas = Math.ceil(n / col);
    const R = Math.floor(lado / 2) - 5, x0 = (L - col * lado) / 2, y0 = topo + (altura - linhas * lado) / 2;
    // A ordem em que entram: embaralhada (sempre a mesma)
    const ordem = [...Array(n).keys()];
    let semente = 7;
    for (let i = n - 1; i > 0; i--) {
        semente = (semente * 1103515245 + 12345) % 2147483648;
        const j = semente % (i + 1);
        [ordem[i], ordem[j]] = [ordem[j], ordem[i]];
    }
    const fichas = [];
    for (const [i, v] of fotos.entries()) {
        avisar(progresso, `Preparando as fotos… ${i + 1} de ${n}`, i / n);
        const t = document.createElement('canvas');
        t.width = t.height = 2 * R;
        await foto(t.getContext('2d'), v, R, R, R);
        const linha = Math.floor(i / col), naLinha = Math.min(col, n - linha * col); // a última linha fica centralizada
        fichas.push({ t, x: x0 + (col - naLinha) * lado / 2 + (i % col) * lado + lado / 2, y: y0 + Math.floor(i / col) * lado + lado / 2, vez: ordem[i] });
    }
    return { fichas, n, R };
}

// O encerramento: o mosaico com as fotos de todos (que depois fica apagado atrás) e o texto
function encerramentoNoTempo(c, d, t, logo, mosaico) {
    if (mosaico) {
        const apaga = 1 - 0.82 * limitar((t - MOSAICO_TEMPO + 0.4) / 0.5);
        for (const f of mosaico.fichas) {
            const p = limitar((t - 0.05 - 1.2 * f.vez / mosaico.n) / 0.3);
            if (p <= 0) continue;
            const k = 0.5 + 0.5 * comPulo(p);
            c.save();
            c.globalAlpha = apaga * limitar(p * 2);
            c.translate(f.x, f.y);
            c.scale(k, k);
            c.drawImage(f.t, -mosaico.R, -mosaico.R);
            c.restore();
        }
        t -= MOSAICO_TEMPO;
        if (t < 0) return;
    }
    textoDoEncerramento(c, d, t, logo);
}

// A faixa verde (com um fio amarelo) que passa na diagonal na troca de cena. trocas = os segundos das trocas
function faixaDeTroca(c, s, trocas) {
    for (const b of trocas) {
        const q = (s - b + 0.32) / 0.64;
        if (q <= 0 || q >= 1) continue;
        const x = -700 + suavizar(q) * (L + 1400), inclina = 520;
        const faixa = (x1, x2, tinta) => {
            c.fillStyle = tinta;
            c.beginPath();
            c.moveTo(x1, 0);
            c.lineTo(x2, 0);
            c.lineTo(x2 - inclina, A);
            c.lineTo(x1 - inclina, A);
            c.closePath();
            c.fill();
        };
        c.save();
        faixa(x, x + 320, hexComAlfa(cor('--rv-destaque'), 0.92));
        faixa(x - 70, x - 30, hexComAlfa(cor('--rv-atencao'), 0.9));
        c.restore();
    }
}

// O texto do encerramento: "FIM DE JOGO", o resumo do ano e "ATÉ 2027", com os três apitos
function textoDoEncerramento(c, d, t, logo) {
    const parte = (t0, dur = 0.6) => limitar((t - t0) / dur);
    c.save();
    let p = parte(0.1);
    c.globalAlpha = p;
    espacar(c, 8);
    escrever(c, 'FIM DE JOGO', L / 2, 800 + (1 - suavizar(p)) * 40, { fonte: '700 110px "Barlow Condensed"', cor: cor('--rv-texto'), max: L - 2 * M, alinhar: 'center' });
    espacar(c, 0);
    p = parte(0.6);
    c.globalAlpha = p;
    escrever(c, d.resumo || '', L / 2, 900, { fonte: '600 44px "Barlow"', cor: cor('--rv-texto-suave'), max: L - 2 * M, alinhar: 'center' });
    p = parte(1.2, 0.7);
    if (p > 0) {
        const k = 0.6 + 0.4 * comPulo(p);
        c.globalAlpha = limitar(p * 2);
        c.save();
        c.translate(L / 2, 1100);
        c.scale(k, k);
        escrever(c, d.ano ? `ATÉ ${d.ano + 1}` : 'ATÉ A PRÓXIMA', 0, 80, { fonte: '700 220px "Barlow Condensed"', cor: cor('--rv-destaque'), max: L - 2 * M, alinhar: 'center' });
        c.restore();
    }
    p = parte(1.9);
    if (logo && p > 0) {
        c.globalAlpha = p;
        c.save();
        c.beginPath();
        c.roundRect(L / 2 - 50, 1290, 100, 100, 22);
        c.clip();
        c.drawImage(logo, L / 2 - 50, 1290, 100, 100);
        c.restore();
    }
    c.restore();
}

// Devolve o link do vídeo (blob:) ou null se o aparelho não grava vídeo.
// dados: { periodo, ano, resumo, cenas: [{ chave, cartao }], corrida, mosaico } (a cena "corrida" vem sem cartão)
export async function gravarRetrospectiva(dados, progresso) {
    if (!window.MediaRecorder || !dados || !(dados.cenas || []).length) return null;
    const audio = await abrirAudio();
    if (!tipoDoVideo(!!audio)) { audio?.close?.(); return null; }
    try {
        await carregarFontes();
        const fundoVideo = document.createElement('canvas');
        fundoVideo.width = L; fundoVideo.height = A;
        const cf = fundoVideo.getContext('2d');
        await fundo(cf);
        await rodape(cf);
        const logo = await imagem(LOGO);
        const mosaico = await prepararMosaico(dados.mosaico || [], progresso);

        const cenas = [];
        let t = ABERTURA;
        for (const [i, cena] of dados.cenas.entries()) {
            avisar(progresso, `Preparando as cenas… ${i + 1} de ${dados.cenas.length}`, i / dados.cenas.length);
            let pronta = null;
            if (cena.chave === 'corrida') {
                const corrida = dados.corrida;
                if (!corrida || !(corrida.passos || []).length) continue;
                const compassos = Math.max(4, Math.min(8, Math.ceil((2.5 + corrida.passos.length * 0.25) / COMPASSO)));
                const tela = document.createElement('canvas');
                tela.width = L; tela.height = A;
                pronta = { tipo: 'corrida', dados: corrida, corrida: await prepararCorrida(corrida), tela, duracao: compassos * COMPASSO };
            } else if (cena.cartao) {
                pronta = await prepararCena(cena.cartao, (COMPASSOS_DA_CENA[cena.chave] || 2) * COMPASSO);
            }
            if (!pronta) continue;
            pronta.inicio = t;
            t += pronta.duracao;
            cenas.push(pronta);
        }
        if (!cenas.length) return null;
        // O mosaico vem antes do "FIM DE JOGO": os apitos finais tocam quando o texto aparece
        const extra = mosaico ? MOSAICO_TEMPO : 0;
        const fimDasCenas = t, duracao = t + extra + ENCERRAMENTO;
        const trocas = [ABERTURA, ...cenas.slice(1).map(x => x.inicio), fimDasCenas];
        let som = null;
        if (audio) { try { som = await somDaCorrida(audio.sampleRate, duracao, fimDasCenas - 0.05 + extra); } catch { som = null; } }

        const tela = document.createElement('canvas');
        tela.width = L; tela.height = A;
        const c = tela.getContext('2d');
        const quadro = async s => {
            c.drawImage(fundoVideo, 0, 0);
            if (s < ABERTURA) aberturaNoTempo(c, dados, s, logo);
            else if (s >= fimDasCenas) encerramentoNoTempo(c, dados, s - fimDasCenas, logo, mosaico);
            else {
                const cena = cenas.find(x => s < x.inicio + x.duracao) || cenas[cenas.length - 1];
                await cenaNoTempo(c, cena, s - cena.inicio);
            }
            faixaDeTroca(c, s, trocas);
        };
        return await gravarTela(tela, duracao, quadro, audio, som, progresso, `retrospectiva-${dados.periodo || 'geral'}`.toLowerCase());
    } finally { audio?.close?.(); }
}
