namespace SumulaCartolaProject.Models;

// =====================================================================
// MEDALHAS E VOTAÇÃO PÓS-JOGO (trazidas do Rivvals, migração 0014).
//
// As medalhas são calculadas aqui no app, com os números das Estatísticas
// (todas as temporadas, app + papel) e os vencedores da votação. Nada
// pesado no banco. A carta do perfil mostra até 3 (a VITRINE), escolhidas
// pelo dono; quem nunca escolheu mostra as 3 melhores.
// =====================================================================

/// <summary>Uma categoria da votação pós-jogo.</summary>
/// <param name="Chave">O que vai para o banco ("bola_murcha").</param>
/// <param name="Zoeira">Categoria de zoeira (as outras são elogio).</param>
public sealed record CategoriaDeVoto(string Chave, string Nome, string Icone, string Pergunta, bool Zoeira);

public static class CategoriasDeVoto
{
    public const string Craque = "craque";

    /// <summary>Todas, na ordem em que aparecem (os elogios primeiro). A mesma lista da migração 0014.</summary>
    public static readonly IReadOnlyList<CategoriaDeVoto> Todas =
    [
        new(Craque, "Craque", "⭐", "Quem foi o melhor em campo?", false),
        new("garcom", "Garçom", "🍽️", "Quem fez o time jogar?", false),
        new("bola_murcha", "Bola murcha", "🎈", "Quem quebrou em campo?", true),
        new("fominha", "Delegado", "👮", "Quem não toca a bola por nada?", true),
        new("reclamao", "Reclamão", "📢", "Quem mais reclamou?", true),
        new("mascarado", "Mascarado", "🎭", "Falou muito, jogou nada.", true),
        new("cone", "Cone", "🚧", "Só sujou o uniforme.", true),
        new("pipoqueiro", "Pipoqueiro", "🍿", "Quem sumiu no jogo?", true),
    ];

    public static CategoriaDeVoto? Achar(string? chave) => Todas.FirstOrDefault(c => c.Chave == chave);
}

// ----- A votação do último jogo (votacao_atual) -----

public sealed record CandidatoDoVoto(Guid AtletaId, string Nome, string? FotoUrl, List<string> Posicoes);

public sealed record VencedorDoVoto(Guid AtletaId, string Nome, string? FotoUrl, int Votos);

/// <param name="Vencedores">Só depois de fechar: o mais votado (empate: todos).</param>
public sealed record CategoriaVotada(CategoriaDeVoto Categoria, Guid? MeuVoto, int Votos, List<VencedorDoVoto> Vencedores);

/// <param name="FechaEm">null = a partida ainda não foi finalizada (fecha 10 min depois).</param>
/// <param name="PossoVotar">Joguei, a conta está ligada e a votação está aberta.</param>
public sealed record VotacaoDoJogo(
    Guid PartidaId, DateTimeOffset DataHora, bool Aberta, DateTimeOffset? FechaEm, bool PossoVotar, bool Jogou,
    int Votantes, List<CandidatoDoVoto> Candidatos, List<CategoriaVotada> Categorias);

/// <summary>Um vencedor de uma votação já fechada (as medalhas da galera).</summary>
public sealed record PremioDaVotacao(Guid PartidaId, DateTimeOffset DataHora, string Categoria, Guid AtletaId);

// ----- As medalhas -----

public sealed record DefinicaoDeConquista(
    string Chave, string Nome, string Descricao, string Tipo, int[] Metas, string Icone, string? Categoria = null, string? Requisito = null);

/// <summary>Uma conquista no perfil (ganha ou ainda não).</summary>
/// <param name="Nivel">0 = ainda não; "niveis": 1 bronze, 2 prata, 3 ouro; "unica" e "vezes": 1.</param>
/// <param name="Atual">Onde a pessoa está (ex.: 37 gols), para o "37 de 50".</param>
/// <param name="ProximaMeta">A próxima meta; null = não tem mais.</param>
/// <param name="Possivel">false = a votação daquela medalha foi desligada: a ganha fica guardada, mas não sobe mais.</param>
public sealed record Conquista(
    string Chave, string Nome, string Descricao, string Tipo, string Icone, int Nivel, int Atual, int? ProximaMeta,
    DateOnly? ConquistadaEm, bool Possivel = true, string? Requisito = null);

public static class CatalogoDeConquistas
{
    public const string Unica = "unica";
    public const string Niveis = "niveis";
    public const string Vezes = "vezes";

    public static string MedalhaDaVotacao(string categoria) => $"{categoria}_da_galera";
    public static string IconeDaVotacao(string categoria) => $"voto_{categoria}";

    /// <summary>
    /// As medalhas (as mesmas do Rivvals, menos as que esta pelada não tem como contar:
    /// Paredão, que precisa de defesa de pênalti na súmula, e Destaque da rodada).
    /// </summary>
    public static readonly IReadOnlyList<DefinicaoDeConquista> Todas =
    [
        new("estreia", "Estreia", "Jogou a primeira partida.", Unica, [1], "estreia"),
        new("primeiro_gol", "Primeiro gol", "Marcou o primeiro gol.", Unica, [1], "primeiro_gol"),
        new("goleador", "Goleador", "Gols marcados.", Niveis, [10, 50, 100], "goleador"),
        new("garcom", "Garçom", "Assistências.", Niveis, [10, 30, 75], "garcom"),
        new("presenca", "Presença", "Jogos disputados.", Niveis, [10, 50, 100], "presenca"),
        new("sem_faltar", "Sem faltar", "Jogos seguidos sem faltar.", Niveis, [5, 10, 20], "chama"),
        new("vencedor", "Vencedor", "Vitórias.", Niveis, [5, 25, 50], "vencedor"),
        new("invicto", "Invicto", "Jogos seguidos sem perder.", Niveis, [5, 10, 20], "invicto"),
        new("hat_trick", "Hat-trick", "3 gols ou mais num jogo.", Vezes, [1], "hat_trick"),
        new("artilheiro_do_jogo", "Artilheiro do jogo", "Fez mais gols que todo mundo num jogo.", Niveis, [1, 10, 25], "artilheiro_do_jogo"),
        new("artilheiro_do_mes", "Artilheiro do mês", "Fez mais gols num mês.", Vezes, [1], "artilheiro_do_mes"),
        new("xerife", "Xerife", "Desarmes.", Niveis, [25, 100, 250], "xerife", Requisito: "Conta só os jogos marcados lance a lance no app."),
        new("muralha", "Muralha", "Defesas do goleiro.", Niveis, [25, 100, 250], "muralha", Requisito: "Conta só os jogos marcados lance a lance no app."),
        new("jogo_limpo", "Jogo limpo", "Jogos seguidos sem cartão amarelo ou vermelho.", Niveis, [10, 25, 50], "jogo_limpo"),
        .. CategoriasDeVoto.Todas.Select(v => new DefinicaoDeConquista(
            MedalhaDaVotacao(v.Chave), $"{v.Nome} da galera", $"Vezes eleito {v.Nome} do jogo na votação.",
            Niveis, [1, 10, 25], IconeDaVotacao(v.Chave), v.Chave, $"A votação \"{v.Nome}\" precisa estar ligada.")),
    ];

    public static string NomeDoNivel(int nivel) => nivel switch { 1 => "Bronze", 2 => "Prata", 3 => "Ouro", _ => "" };
}

/// <summary>A conta das medalhas de um atleta (pura, sem banco).</summary>
public static class CalculoDeConquistas
{
    /// <param name="tela">As Estatísticas de TODAS as temporadas (CarregarAsync(null)).</param>
    /// <param name="premios">Os vencedores das votações fechadas.</param>
    /// <param name="ligadas">As categorias da votação ligadas agora.</param>
    public static List<Conquista> Calcular(Guid atletaId, TelaEstatisticas tela, IReadOnlyList<PremioDaVotacao> premios, IReadOnlySet<string> ligadas)
    {
        var valor = new Dictionary<string, int>();
        var diaDaMeta = new Dictionary<(string, int), DateOnly>();
        var definicoes = CatalogoDeConquistas.Todas.ToDictionary(d => d.Chave);

        void Anotar(string chave, int novo, DateOnly? dia)
        {
            valor[chave] = novo;
            if (dia is not { } d) return;
            foreach (var meta in definicoes[chave].Metas)
                if (novo >= meta) diaDaMeta.TryAdd((chave, meta), d);
        }
        int Valor(string chave) => valor.GetValueOrDefault(chave);

        int semFaltar = 0, melhorSemFaltar = 0, semCartao = 0, melhorSemCartao = 0, semPerder = 0, melhorSemPerder = 0;
        var golsNoMes = new Dictionary<(int Ano, int Mes), (Dictionary<Guid, int> Gols, DateOnly Ultimo)>();
        var hoje = DateOnly.FromDateTime(DateTime.Now);

        foreach (var jogo in tela.Jogos.Where(j => j.DataHora is not null).OrderBy(j => j.DataHora))
        {
            var dia = DateOnly.FromDateTime(jogo.DataHora!.Value.DateTime);

            // Artilheiro do mês: os gols de todo mundo no mês
            var mes = (dia.Year, dia.Month);
            if (!golsNoMes.TryGetValue(mes, out var m)) m = (new(), dia);
            foreach (var q in jogo.QuemJogou.Where(q => q.Gols > 0))
                m.Gols[q.AtletaId] = m.Gols.GetValueOrDefault(q.AtletaId) + q.Gols;
            golsNoMes[mes] = (m.Gols, dia);

            var eu = jogo.QuemJogou.FirstOrDefault(q => q.AtletaId == atletaId);
            if (eu is null)
            {
                semFaltar = 0;
                continue;
            }

            Anotar("estreia", 1, dia);
            Anotar("presenca", Valor("presenca") + 1, dia);
            semFaltar++;
            melhorSemFaltar = Math.Max(melhorSemFaltar, semFaltar);
            Anotar("sem_faltar", melhorSemFaltar, dia);

            // O resultado do meu lado (sem time: não conta para vitória nem invicto)
            int? saldo = eu.Lado == TimePelada.Vermelho ? jogo.PlacarVermelho - jogo.PlacarAmarelo
                : eu.Lado == TimePelada.Amarelo ? jogo.PlacarAmarelo - jogo.PlacarVermelho : null;
            if (saldo > 0) Anotar("vencedor", Valor("vencedor") + 1, dia);
            if (saldo is not null)
            {
                semPerder = saldo < 0 ? 0 : semPerder + 1;
                melhorSemPerder = Math.Max(melhorSemPerder, semPerder);
                Anotar("invicto", melhorSemPerder, dia);
            }

            if (eu.Gols > 0)
            {
                Anotar("primeiro_gol", 1, dia);
                Anotar("goleador", Valor("goleador") + eu.Gols, dia);
            }
            if (eu.Assistencias > 0) Anotar("garcom", Valor("garcom") + eu.Assistencias, dia);
            if (eu.Gols >= 3) Anotar("hat_trick", Valor("hat_trick") + 1, dia);
            if (eu.Gols > 0 && eu.Gols >= jogo.QuemJogou.Max(q => q.Gols))
                Anotar("artilheiro_do_jogo", Valor("artilheiro_do_jogo") + 1, dia);

            semCartao = eu.Amarelos + eu.Vermelhos > 0 ? 0 : semCartao + 1;
            melhorSemCartao = Math.Max(melhorSemCartao, semCartao);
            Anotar("jogo_limpo", melhorSemCartao, dia);
        }

        // Só os meses que já acabaram
        foreach (var ((ano, mes), (gols, ultimo)) in golsNoMes.OrderBy(x => x.Key))
        {
            if (ano == hoje.Year && mes == hoje.Month) continue;
            if (gols.Count == 0) continue;
            var maior = gols.Values.Max();
            if (gols.GetValueOrDefault(atletaId) == maior)
                Anotar("artilheiro_do_mes", Valor("artilheiro_do_mes") + 1, ultimo);
        }

        // Desarmes e defesas: só existem nos jogos lance a lance (o total, sem o dia)
        if (tela.Atletas.FirstOrDefault(a => a.AtletaId == atletaId) is { } est)
        {
            Anotar("xerife", est.Lance(LancesSumula.Desarme), null);
            Anotar("muralha", est.Lance(LancesSumula.Defesa), null);
        }

        foreach (var p in premios.Where(p => p.AtletaId == atletaId).OrderBy(p => p.DataHora))
        {
            var chave = CatalogoDeConquistas.MedalhaDaVotacao(p.Categoria);
            if (definicoes.ContainsKey(chave))
                Anotar(chave, Valor(chave) + 1, DateOnly.FromDateTime(p.DataHora.DateTime));
        }

        var lista = new List<Conquista>();
        foreach (var d in CatalogoDeConquistas.Todas)
        {
            var atual = Valor(d.Chave);
            var batidas = d.Metas.Where(meta => atual >= meta).ToList();
            var nivel = d.Tipo == CatalogoDeConquistas.Niveis ? batidas.Count : batidas.Count > 0 ? 1 : 0;

            // Medalha de votação desligada: some, a não ser que já tenha ganho.
            var fora = d.Categoria is { } cat && !ligadas.Contains(cat);
            if (fora && nivel == 0) continue;

            DateOnly? quando = batidas.Count == 0 ? null
                : diaDaMeta.TryGetValue((d.Chave, d.Tipo == CatalogoDeConquistas.Niveis ? batidas[^1] : d.Metas[0]), out var q) ? q : null;
            int? proxima = d.Tipo == CatalogoDeConquistas.Vezes || fora ? null : d.Metas.Cast<int?>().FirstOrDefault(meta => meta > atual);

            lista.Add(new Conquista(d.Chave, d.Nome, d.Descricao, d.Tipo, d.Icone, nivel, atual, proxima, quando, !fora, d.Requisito));
        }
        return lista;
    }
}

/// <summary>A VITRINE da carta: até 3 medalhas escolhidas pelo dono.</summary>
public static class Vitrine
{
    public const int Maximo = 3;

    /// <summary>Escolhidas (não null): as que a pessoa TEM, na ordem que escolheu. null: as 3 melhores.</summary>
    public static List<Conquista> Mostrar(List<Conquista> conquistas, IReadOnlyList<string>? escolhidas)
    {
        var ganhas = conquistas.Where(c => c.Nivel > 0).ToList();
        if (escolhidas is not null)
            return escolhidas.Select(ch => ganhas.FirstOrDefault(c => c.Chave == ch)).OfType<Conquista>().Take(Maximo).ToList();

        return ganhas.Select((c, i) => (c, i))
            .OrderByDescending(x => x.c.Tipo == CatalogoDeConquistas.Niveis ? x.c.Nivel : 1)
            .ThenBy(x => x.i)
            .Select(x => x.c).Take(Maximo).ToList();
    }

    /// <summary>"Ouro", "3x"... (o que vai embaixo da medalha na carta).</summary>
    public static string? TextoDoNivel(Conquista c) => c.Tipo switch
    {
        CatalogoDeConquistas.Niveis => CatalogoDeConquistas.NomeDoNivel(c.Nivel),
        CatalogoDeConquistas.Vezes => c.Atual > 1 ? $"{c.Atual}x" : null,
        _ => null,
    };

    /// <summary>"37 de 50 · Prata", "Ganhou em 12/03/2025"...</summary>
    public static string Resumo(Conquista c)
    {
        if (c.Nivel == 0)
            return c.ProximaMeta is { } meta && c.Tipo == CatalogoDeConquistas.Niveis ? $"{c.Atual} de {meta}" : "Ainda não";
        return c.Tipo switch
        {
            CatalogoDeConquistas.Niveis => c.ProximaMeta is { } prox
                ? $"{CatalogoDeConquistas.NomeDoNivel(c.Nivel)} · {c.Atual} de {prox}"
                : $"{CatalogoDeConquistas.NomeDoNivel(c.Nivel)} · {c.Atual}",
            CatalogoDeConquistas.Vezes => c.Atual == 1 ? "1 vez" : $"{c.Atual} vezes",
            _ => c.ConquistadaEm is { } dia ? $"Em {dia:dd/MM/yyyy}" : "Ganhou",
        };
    }
}
