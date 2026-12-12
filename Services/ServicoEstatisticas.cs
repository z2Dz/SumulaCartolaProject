using System.Globalization;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;
using static Supabase.Postgrest.Constants;

namespace SumulaCartolaProject.Servicos;

/// <summary>Erro ao carregar as estatísticas, com texto pronto para mostrar.</summary>
public class ErroEstatisticasException(string mensagem) : Exception(mensagem);

/// <summary>Tela de Estatísticas: uma chamada à função estatisticas (migração 0003).</summary>
public class ServicoEstatisticas(Supabase.Client supabase)
{
    // Horário de Brasília (sem horário de verão desde 2019). O ano do filtro também é o de Brasília.
    private static readonly TimeSpan Brasilia = TimeSpan.FromHours(-3);

    // Cada ano fica guardado 3 minutos (as estatísticas só mudam quando o admin finaliza uma partida)
    private static readonly TimeSpan Validade = TimeSpan.FromMinutes(3);
    private readonly Dictionary<int, (DateTime Em, Task<TelaEstatisticas> Pedido)> guardadas = new();

    /// <summary>Esquece as estatísticas guardadas (o admin, ao finalizar ou reabrir).</summary>
    public void EsquecerGuardadas() => guardadas.Clear();

    /// <summary>Ano null = todas as temporadas. Guardado por uns minutos (não altere a tela devolvida).</summary>
    public async Task<TelaEstatisticas> CarregarAsync(int? ano)
    {
        var chave = ano ?? 0;
        if (!guardadas.TryGetValue(chave, out var g) || DateTime.UtcNow - g.Em > Validade || g.Pedido.IsFaulted || g.Pedido.IsCanceled)
            guardadas[chave] = g = (DateTime.UtcNow, LerAsync(ano));
        try { return await g.Pedido; }
        catch { guardadas.Remove(chave); throw; }
    }

    private async Task<TelaEstatisticas> LerAsync(int? ano)
    {
        JObject? raiz;
        try
        {
            var resp = await supabase.Rpc("estatisticas", new Dictionary<string, object> { ["p_ano"] = ano! });
            using var leitor = new JsonTextReader(new StringReader(resp?.Content ?? "null")) { DateParseHandling = DateParseHandling.None };
            raiz = JToken.Load(leitor) as JObject;
        }
        catch (Exception ex)
        {
            throw new ErroEstatisticasException(
                ex.Message.Contains("estatisticas", StringComparison.OrdinalIgnoreCase) && ex.Message.Contains("function", StringComparison.OrdinalIgnoreCase)
                    ? "As estatísticas ainda não foram ativadas. Peça ao admin para rodar a migração 0003."
                    : "Não foi possível carregar as estatísticas. Tente de novo.");
        }

        var tela = new TelaEstatisticas();
        if (raiz is null) return tela;

        tela.Anos = (raiz["anos"] as JArray ?? new JArray()).Select(x => (int)x).OrderByDescending(x => x).ToList();

        foreach (var j in raiz["jogos"] as JArray ?? new JArray())
        {
            tela.Jogos.Add(new JogoEstatistica
            {
                Id = Guid.Parse((string)j["id"]!),
                Rodada = Inteiro(j["rodada"]),
                DataHora = DateTimeOffset.TryParse((string?)j["data_hora"], CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d.ToOffset(Brasilia) : null,
                PlacarVermelho = Inteiro(j["placar_casa"]) ?? 0,
                PlacarAmarelo = Inteiro(j["placar_visitante"]) ?? 0,
                Presentes = Inteiro(j["presentes"]) ?? 0,
                Gols = Inteiro(j["gols"]) ?? 0,
                Assistencias = Inteiro(j["assistencias"]) ?? 0,
                Amarelos = Inteiro(j["amarelos"]) ?? 0,
                Azuis = Inteiro(j["azuis"]) ?? 0,
                Vermelhos = Inteiro(j["vermelhos"]) ?? 0,
                Artilheiros = (j["artilheiros"] as JArray ?? new JArray()).Select(x => (string?)x ?? "").ToList(),
                QuemJogou = (j["quem_jogou"] as JArray ?? new JArray()).Select(q => new QuemJogou
                {
                    AtletaId = Guid.Parse((string)q["atleta_id"]!),
                    Nome = (string?)q["nome"] ?? "",
                    Lado = (string?)q["lado"] ?? TimePelada.Vermelho,
                    Gols = Inteiro(q["gol"]) ?? 0,
                    Assistencias = Inteiro(q["assistencia"]) ?? 0,
                    Amarelos = Inteiro(q["amarelo"]) ?? 0,
                    Azuis = Inteiro(q["azul"]) ?? 0,
                    Vermelhos = Inteiro(q["vermelho"]) ?? 0,
                    GolsContra = Inteiro(q["gol_contra"]) ?? 0
                }).ToList()
            });
        }

        foreach (var a in raiz["atletas"] as JArray ?? new JArray())
        {
            tela.Atletas.Add(new AtletaEstatistica
            {
                AtletaId = Guid.Parse((string)a["atleta_id"]!),
                Nome = (string?)a["nome"] ?? "",
                FotoUrl = a["foto_url"]?.Type == JTokenType.Null ? null : (string?)a["foto_url"],
                Posicoes = (a["posicoes"] as JArray ?? new JArray())
                    .Select(x => PosicoesAtleta.Sigla((string?)x)).Where(s => s != "").Distinct().ToList(),
                Ativo = a["ativo"]?.Type != JTokenType.Boolean || (bool)a["ativo"]!,
                EuMesmo = a["eu"]?.Type == JTokenType.Boolean && (bool)a["eu"]!,
                Jogos = Inteiro(a["jogos"]) ?? 0,
                Vitorias = Inteiro(a["vitorias"]) ?? 0,
                Empates = Inteiro(a["empates"]) ?? 0,
                Derrotas = Inteiro(a["derrotas"]) ?? 0,
                Lances = Contagens(a["lances"]),
                Ultimo = Contagens(a["ultimo"])
            });
        }
        foreach (var a in tela.Atletas) a.JogosApp = a.Jogos;

        // As súmulas de PAPEL do período (Temporada) entram junto: jogos, gols, assistências, cartões e V/E/D.
        // Sem login (ou se der erro) fica só o que veio do app.
        try { await JuntarPapelAsync(tela, ano); }
        catch (Exception) { /* fica só o app */ }

        tela.Jogos = tela.Jogos.OrderByDescending(j => j.DataHora ?? DateTimeOffset.MinValue).ToList();
        return tela;
    }

    /// <summary>Id de tela (Guid) de um jogo de papel, que no banco é um número.</summary>
    private static Guid IdDoPapel(long id) => new((int)(id & 0xFFFFFFFF), (short)(id >> 32), 0x7061, [0x70, 0x65, 0x6c, 0, 0, 0, 0, 1]);

    private async Task JuntarPapelAsync(TelaEstatisticas tela, int? ano)
    {
        // Os jogos de papel, todos (de 1000 em 1000), e só os do ano escolhido
        var jogos = new List<TemporadaJogoDb>();
        for (var de = 0; ; de += 1000)
        {
            var pagina = (await supabase.From<TemporadaJogoDb>().Order("id", Ordering.Ascending).Range(de, de + 999).Get()).Models;
            jogos.AddRange(pagina);
            if (pagina.Count < 1000) break;
        }
        if (ano is { } esse) jogos = jogos.Where(j => j.Data.Year == esse).ToList();
        if (jogos.Count == 0) return;

        var linhas = new List<TemporadaJogoAtletaDb>();
        foreach (var bloco in jogos.Select(j => (object)j.Id).Chunk(80))
            linhas.AddRange((await supabase.From<TemporadaJogoAtletaDb>().Filter("jogo_id", Operator.In, bloco.ToList()).Get()).Models);

        // Quem só jogou no papel não veio da função estatisticas: nome, foto e posições saem da tabela de atletas
        var faltam = linhas.Select(l => l.AtletaId).Distinct().Where(id => tela.Atletas.All(a => a.AtletaId != id)).ToList();
        var cadastro = new Dictionary<Guid, AtletaDaFichaDb>();
        foreach (var bloco in faltam.Select(id => (object)id.ToString()).Chunk(80))
            foreach (var a in (await supabase.From<AtletaDaFichaDb>().Filter("id", Operator.In, bloco.ToList()).Get()).Models)
                cadastro[a.Id] = a;
        var eu = Guid.TryParse(supabase.Auth.CurrentUser?.Id, out var u) ? u : (Guid?)null;
        var nomes = tela.Atletas.ToDictionary(a => a.AtletaId, a => a.Nome);
        foreach (var a in cadastro.Values) nomes[a.Id] = a.Nome;

        // A data do último jogo de cada um no app (para saber se o último jogo dele foi no papel)
        var ultimoNoApp = new Dictionary<Guid, DateTimeOffset>();
        foreach (var j in tela.Jogos.Where(j => j.DataHora is not null))
            foreach (var q in j.QuemJogou)
                if (!ultimoNoApp.TryGetValue(q.AtletaId, out var d) || j.DataHora > d) ultimoNoApp[q.AtletaId] = j.DataHora!.Value;

        var ultimoNoPapel = new Dictionary<Guid, (DateTimeOffset Data, TemporadaJogoAtletaDb Linha)>();
        foreach (var jogo in jogos)
        {
            var doJogo = linhas.Where(l => l.JogoId == jogo.Id).ToList();
            if (doJogo.Count == 0) continue;
            var data = new DateTimeOffset(jogo.Data.Date, Brasilia);
            // Placar do papel: gols do lado + gols contra do outro lado (igual à migração 0009)
            var vermelho = doJogo.Where(l => l.Lado == "vermelho").Sum(l => l.Gols) + doJogo.Where(l => l.Lado != "vermelho").Sum(l => l.GolsContra);
            var amarelo = doJogo.Where(l => l.Lado != "vermelho").Sum(l => l.Gols) + doJogo.Where(l => l.Lado == "vermelho").Sum(l => l.GolsContra);
            var maxGols = doJogo.Max(l => l.Gols);

            tela.Jogos.Add(new JogoEstatistica
            {
                Id = IdDoPapel(jogo.Id),
                Papel = true,
                Obs = jogo.Obs,
                DataHora = data,
                PlacarVermelho = vermelho,
                PlacarAmarelo = amarelo,
                Presentes = doJogo.Count,
                Gols = doJogo.Sum(l => l.Gols),
                Assistencias = doJogo.Sum(l => l.Assistencias),
                Amarelos = doJogo.Sum(l => l.Amarelos),
                Azuis = doJogo.Sum(l => l.Azuis),
                Vermelhos = doJogo.Sum(l => l.Vermelhos),
                Artilheiros = maxGols > 0 ? doJogo.Where(l => l.Gols == maxGols).Select(l => nomes.GetValueOrDefault(l.AtletaId, "?")).ToList() : new(),
                QuemJogou = doJogo.Select(l => new QuemJogou
                {
                    AtletaId = l.AtletaId,
                    Nome = nomes.GetValueOrDefault(l.AtletaId, "?"),
                    Lado = l.Lado == "vermelho" ? TimePelada.Vermelho : TimePelada.Amarelo,
                    Gols = l.Gols, Assistencias = l.Assistencias, Amarelos = l.Amarelos, Azuis = l.Azuis,
                    Vermelhos = l.Vermelhos, GolsContra = l.GolsContra
                }).OrderByDescending(q => q.Gols).ThenBy(q => q.Nome).ToList()
            });

            foreach (var l in doJogo)
            {
                var a = tela.Atletas.FirstOrDefault(x => x.AtletaId == l.AtletaId);
                if (a is null)
                {
                    var c = cadastro.GetValueOrDefault(l.AtletaId);
                    a = new AtletaEstatistica
                    {
                        AtletaId = l.AtletaId,
                        Nome = nomes.GetValueOrDefault(l.AtletaId, "?"),
                        FotoUrl = c?.FotoUrl,
                        Posicoes = (c?.Posicoes ?? new()).Select(PosicoesAtleta.Sigla).Where(s => s != "").Distinct().ToList(),
                        Ativo = c?.Ativo ?? true,
                        EuMesmo = eu is not null && c?.UsuarioId == eu
                    };
                    tela.Atletas.Add(a);
                }
                a.Jogos++;
                var meu = l.Lado == "vermelho" ? vermelho - amarelo : amarelo - vermelho;
                if (meu > 0) a.Vitorias++; else if (meu == 0) a.Empates++; else a.Derrotas++;
                Somar(a.Lances, LancesSumula.Gol, l.Gols);
                Somar(a.Lances, LancesSumula.Assistencia, l.Assistencias);
                Somar(a.Lances, LancesSumula.GolContra, l.GolsContra);
                Somar(a.Lances, LancesSumula.Amarelo, l.Amarelos);
                Somar(a.Lances, LancesSumula.Azul, l.Azuis);
                Somar(a.Lances, LancesSumula.Vermelho, l.Vermelhos);
                if (!ultimoNoPapel.TryGetValue(l.AtletaId, out var up) || data > up.Data) ultimoNoPapel[l.AtletaId] = (data, l);
            }
        }

        // Se o último jogo dele foi no papel, o "último jogo" dos lances que o papel guarda sai de lá
        foreach (var (id, (data, l)) in ultimoNoPapel)
        {
            if (ultimoNoApp.TryGetValue(id, out var noApp) && noApp >= data) continue;
            var a = tela.Atletas.First(x => x.AtletaId == id);
            a.Ultimo = new Dictionary<string, int>(a.Ultimo)
            {
                [LancesSumula.Gol] = l.Gols, [LancesSumula.Assistencia] = l.Assistencias, [LancesSumula.GolContra] = l.GolsContra,
                [LancesSumula.Amarelo] = l.Amarelos, [LancesSumula.Azul] = l.Azuis, [LancesSumula.Vermelho] = l.Vermelhos
            };
        }

        foreach (var anoDoPapel in jogos.Select(j => j.Data.Year).Distinct())
            if (!tela.Anos.Contains(anoDoPapel)) tela.Anos.Add(anoDoPapel);
        tela.Anos = tela.Anos.OrderByDescending(x => x).ToList();
    }

    private static void Somar(Dictionary<string, int> d, string chave, int n)
    {
        if (n > 0) d[chave] = d.GetValueOrDefault(chave) + n;
    }

    /// <summary>A linha do tempo de um jogo (migração 0004). Vazia se o jogo não tem lances guardados ou a migração não rodou.</summary>
    public async Task<List<LanceSalvo>> LancesDoJogoAsync(Guid partidaId)
    {
        try
        {
            var resp = await supabase.Rpc("obter_lances", new Dictionary<string, object> { ["p_partida"] = partidaId });
            using var leitor = new JsonTextReader(new StringReader(resp?.Content ?? "[]")) { DateParseHandling = DateParseHandling.None };
            return (JToken.Load(leitor) as JArray ?? new JArray()).Select(ServicoSumula.LerLance).ToList();
        }
        catch (Exception)
        {
            return new();
        }
    }

    private static Dictionary<string, int> Contagens(JToken? t) =>
        t is JObject o
            ? o.Properties().ToDictionary(p => p.Name, p => Inteiro(p.Value) ?? 0)
            : new Dictionary<string, int>();

    private static int? Inteiro(JToken? t) =>
        t is null || t.Type == JTokenType.Null ? null : (int)Math.Round((double)t);
}
