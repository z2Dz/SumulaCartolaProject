// Arrastar o símbolo na prévia do escudo (Pages/EscudoTime.razor, vindo do Rivvals).
//
// O Blazor recebe os eventos do ponteiro (mouse ou dedo), mas não sabe o
// tamanho do escudo na tela nem consegue "segurar" o ponteiro. Isto faz as
// duas coisas, no começo do arraste:
//   - setPointerCapture: o arraste continua mesmo se o dedo sair do escudo;
//   - devolve a largura e a altura do escudo na tela (em px), para a tela
//     converter "quanto o dedo andou" em unidades do desenho (100 x 120).

export function comecarArraste(elemento, idDoPonteiro) {
    try {
        elemento.setPointerCapture(idDoPonteiro);
    } catch {
        // Alguns navegadores recusam se o ponteiro já foi solto: segue sem capturar.
    }
    const caixa = elemento.getBoundingClientRect();
    return { largura: caixa.width, altura: caixa.height };
}

// As fileiras que rolam para o lado (formas, padrões, símbolos) não mostram
// a barra de rolagem. No celular o dedo já rola; no computador, isto deixa:
//   - segurar com o mouse e arrastar para o lado;
//   - rolar com a roda do mouse (para cima/baixo vira para os lados).
// Fica ligado UMA vez na área das abas (raiz) e vale para qualquer
// ".fileira" lá dentro, mesmo as que aparecem depois (ao trocar de aba).
// Se o mouse andou de verdade, o clique do fim do arraste é ignorado, para
// não escolher sem querer a opção que estava embaixo do mouse.
export function ativarRolagemArrastando(raiz) {
    if (!raiz || raiz.dataset.rolagemArrastando) {
        return;
    }
    raiz.dataset.rolagemArrastando = "1";

    const andouDeVerdade = 4; // px: menos que isso ainda é um clique
    let fileira = null;
    let inicioX = 0;
    let rolagemInicial = 0;
    let arrastou = false;

    raiz.addEventListener("pointerdown", (e) => {
        if (e.pointerType !== "mouse" || e.button !== 0) {
            return;
        }
        fileira = e.target.closest(".fileira");
        if (!fileira) {
            return;
        }
        inicioX = e.clientX;
        rolagemInicial = fileira.scrollLeft;
        arrastou = false;
    });

    window.addEventListener("pointermove", (e) => {
        if (!fileira) {
            return;
        }
        const andou = e.clientX - inicioX;
        if (Math.abs(andou) > andouDeVerdade) {
            arrastou = true;
            fileira.classList.add("rolando");
        }
        if (arrastou) {
            fileira.scrollLeft = rolagemInicial - andou;
        }
    });

    window.addEventListener("pointerup", () => {
        if (fileira) {
            fileira.classList.remove("rolando");
        }
        fileira = null;
    });

    // O clique que vem logo depois de um arraste não escolhe nada.
    raiz.addEventListener("click", (e) => {
        if (arrastou) {
            e.preventDefault();
            e.stopPropagation();
            arrastou = false;
        }
    }, true);

    // Roda do mouse: para cima/baixo rola a fileira para os lados.
    raiz.addEventListener("wheel", (e) => {
        const alvo = e.target.closest(".fileira");
        if (!alvo || Math.abs(e.deltaY) <= Math.abs(e.deltaX)) {
            return;
        }
        const podeRolar = alvo.scrollWidth > alvo.clientWidth;
        if (podeRolar) {
            alvo.scrollLeft += e.deltaY;
            e.preventDefault();
        }
    }, { passive: false });
}

// As setas ‹ › nas pontas de uma fileira: rolam quase uma "tela" da fileira
// para o lado (sobra um pedaço do que já estava à vista, para não se perder).
export function rolarFileira(fileira, direcao) {
    if (!fileira) {
        return;
    }
    fileira.scrollBy({ left: direcao * fileira.clientWidth * 0.8, behavior: "smooth" });
}
