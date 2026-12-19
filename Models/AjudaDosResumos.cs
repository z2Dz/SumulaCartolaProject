namespace SumulaCartolaProject.Models;

/// <summary>
/// O "?" de cada aba do gerador de resumos (Estatísticas › Resumos, só admin): o que cada imagem mostra e como conta.
/// Mudou uma imagem em Models/Retrospectiva.cs? Mude o texto aqui também.
/// </summary>
public static class AjudaDosResumos
{
    public sealed record Item(string Imagem, string Explicacao);

    public static readonly IReadOnlyList<Item> UltimoJogo =
    [
        new("Resultado", "O placar do último jogo e quem fez gol ou deu assistência (até 7; o resto vai no rodapé com os presentes)."),
        new("Destaques", "Os votados, o artilheiro (hat-trick com 3 ou mais), o garçom, as estreias, quem chegou a 10, 20, 30 gols no ano, sequências que estão valendo (3 ou mais), cartões e gols contra. Quem fez exatamente o mesmo lance fica na mesma linha."),
        new("Como fica o ano", "Depois desse jogo: Vermelho x Amarelo no ano, os números do ano e quem lidera artilharia, assistências, participações, presença, vitórias e aproveitamento."),
    ];

    public static readonly IReadOnlyList<Item> Mes =
    [
        new("Capa", "Os gols, os jogos, os atletas e as vitórias de cada time no mês."),
        new("Craque do mês", "Quem fez mais gols no mês (empate: a melhor nota, depois quem jogou menos), com o campo, o radar e os gols."),
        new("Destaques do mês", "Ataque, raça e curiosidades do mês juntos, em quadradinhos."),
        new("Num jogo só", "O que alguém fez numa partida do mês: mais gols, assistências, cartões, gols contra; e os jogos: o mais quente, a maior goleada, o time que mais marcou, o placar mais magro e o mais cheio."),
        new("Fora da curva", "O amuleto (vence quando marca; 3 jogos marcando no mês), fiel à camisa, santo, garçom raiz, gols que não salvaram, hat-tricks, pé torto e estreia com gol."),
        new("Votação", "Quem mais vezes foi escolhido em cada categoria da votação no mês."),
        new("Sequências", "As maiores sequências do mês: vitórias, invicto, marcando, dando assistência, derrotas, jejum de vitória e de gol."),
        new("Jogo histórico", "O jogo com mais gols do mês, com os números só dele."),
    ];

    public static readonly IReadOnlyList<Item> Temporada =
    [
        new("Capa", "Gols, jogos, atletas, média de presentes, assistências, cartões, estreias e Vermelho x Amarelo no ano."),
        new("Calendário", "Cada mês: quem venceu mais (Vermelho ou Amarelo), as vitórias, os empates e os gols de cada time."),
        new("Craque", "Quem fez mais gols no ano (empate: a melhor nota, depois quem jogou menos): os números, o campo com as posições, o radar e os gols mês a mês."),
        new("Seleção do ano", "Os 11 de maior nota (mínimo de jogos) no esquema que rende mais, comparando cada um com a média da posição dele."),
        new("Top 5 por posição", "Os 5 de maior nota na posição (goleiro, zagueiro, lateral, meia, atacante): cada um é comparado só com quem joga na mesma posição, com os pesos dela (desarme vale mais para zagueiro, assistência para meia, defesa para goleiro) e, para goleiro, zagueiro e lateral, os gols que o time sofreu por jogo. Cada um entra pela posição principal (Admin › Editar atleta); se uma posição ficar com menos de 5, completa com quem tem ela como secundária e depois como terciária. Ninguém aparece em duas listas. Precisa do mínimo de jogos do ano, menos goleiro: basta ter jogado."),
        new("Melhor sequência", "As maiores sequências do ano: jogos seguidos marcando, vitórias seguidas, invicto (sem perder, quando tem empate no meio) e sem faltar (jogos seguidos da pelada em que ele esteve). Embaixo de cada uma, a linha do tempo do ano: cada traço é um jogo dele na data em que foi (verde = marcou, venceu ou estava; cinza = empate; vermelho = derrota; escuro = não marcou ou faltou), e a sequência fica na faixa amarela, com as datas do começo e do fim."),
        new("Mais regular", "Quem mais esteve presente: os jogos que jogou, a % de presença e os meses em que não faltou nenhuma vez."),
        new("Rei do clássico", "Quem mais fez gols jogando pelo Vermelho e quem mais fez pelo Amarelo (os 3 de cada lado)."),
        new("Ataque", "Artilheiro, garçom, participações em gol, finalizador, maestro, melhor média e revelação."),
        new("Raça", "Sempre presente, mais vitórias, pé quente, xerife, paredão, jogo limpo e pé pesado."),
        new("Votação", "Quem mais vezes foi escolhido em cada categoria da votação no ano."),
        new("Sequências", "As maiores sequências do ano: vitórias, invicto, marcando, dando assistência, derrotas, jejum de vitória e de gol."),
        new("Duplas e rivalidades", "Dupla de ouro (vitórias juntos), de gol, pé frio, o freguês, o maior clássico e o vira-casaca (mínimo de 5 jogos juntos)."),
        new("Na ponta do lápis", "O decisivo (gols em vitórias por 1), o placar mais comum, jogos decididos por 1 gol, empates, mais empates, mais derrotas e o pé frio. Estatística sem ninguém não aparece."),
        new("Num jogo só", "Mais gols num único jogo, mais assistências num jogo, mais cartões num mês, mais gols contra num jogo, o jogo mais quente, a maior goleada, o time que mais marcou num jogo, o placar mais magro e o recorde de presentes."),
        new("Fora da curva", "O amuleto (vence quando marca; 5 jogos marcando), o mês iluminado, fiel à camisa, santo, garçom raiz, gols que não salvaram, sempre balança a rede, estreia com gol, mais hat-tricks, pé torto e o mês com mais gols."),
        new("Jogo histórico", "O jogo com mais gols do ano (empate: a maior diferença), com os números só dele."),
        new("Cartola", "O ranking do Cartola da pelada e a maior rodada (precisa da migração 0015)."),
    ];

    public static readonly IReadOnlyList<Item> Listas =
    [
        new("Artilharia", "Todos que marcaram, do maior para o menor (empate: mesma colocação; quem jogou menos vem antes)."),
        new("Garçons", "Todos com assistência, com a média por jogo."),
        new("Médias", "Gols por jogo de quem jogou o mínimo de jogos do ano."),
        new("Xerifes e Paredões", "Desarmes e defesas: só existem nas súmulas lance a lance do app."),
        new("Cartões", "Todos os cartões do ano (súmulas do app, de papel e os totais digitados), o mais grave primeiro no empate."),
        new("Data", "No topo vai a data em que a lista foi gerada."),
    ];

    public static readonly IReadOnlyList<Item> Cartinhas =
    [
        new("Cartinha", "Uma imagem por atleta escolhido, com foto, nota da temporada, campo com as posições, radar e os números do período (o ano escolhido em cima)."),
        new("Como escolher", "Marque os atletas na lista (dá para buscar pelo nome) e toque em Gerar. Depois, na prévia, escolha quais vão."),
    ];

    public static readonly IReadOnlyList<Item> Video =
    [
        new("Retrospectiva", "Cerca de 1 minuto com o melhor do ano, animado: abertura, o ano em números (contando), o calendário (os meses acendendo), a corrida da artilharia, o craque, o ataque (com o campo e o radar de cada premiado), o jogo histórico, a maior goleada, a seleção do ano (os 11 entrando no campo) e o encerramento com as fotos de todo mundo. Cada cena troca no ritmo da música."),
        new("Corrida da artilharia", "Uma das cenas da retrospectiva, com os gols somados jogo a jogo: as barras dos 10 primeiros crescem e trocam de lugar, com a data de cada jogo em cima. Entra quem chegou a estar no top 10 em algum momento."),
        new("Som", "Começa com o apito do árbitro, tem música durante o vídeo e termina com os três apitos do fim de jogo. A música e os apitos são gerados no próprio aparelho."),
        new("Como gravar", "O vídeo é gravado no aparelho, em pé (1080×1920), e leva o tempo do próprio vídeo (cerca de 1 minuto): deixe a tela aberta até terminar. Depois, Enviar vídeo ou Salvar vídeo."),
    ];
}
