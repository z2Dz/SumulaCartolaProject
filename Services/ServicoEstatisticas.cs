using System.Globalization;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;
using static Supabase.Postgrest.Constants;

namespace SumulaCartolaProject.Servicos;

/// <summary>Erro ao carregar as estatísticas, com texto pronto para mostrar.</summary>
public class ErroEstatisticasException(string mensagem) : Exception(mensagem);

/// <summary>Tela de Estatísticas: uma chamada à função estatisticas (migração 0003).</summary>
public class ServicoEstatisticas(Supabase.Client supabase, ServicoTemporada temporada)
{
    // Horário de Brasília (sem horário de verão desde 2019). O ano do filtro também é o de Brasília.
    private static readonly TimeSpan Brasilia = TimeSpan.FromHours(-3);

    // Cada ano fica guardado 3 minutos (as estatísticas só mudam quando o admin finaliza uma partida)
    private static readonly TimeSpan Validade = TimeSpan.FromMinutes(3);
    private readonly Dictionary<int, (DateTime Em, Task<TelaEstatisticas> Pedido)> guardadas = new();

    /// <summary>
    /// A parte do Cartola da retrospectiva (função retrospectiva_cartola, migração 0015; só admin).
    /// null = sem a migração ou sem permissão: a retrospectiva sai sem a imagem do Cartola.
    /// </summary>
    public async Task<Newtonsoft.Json.Linq.JObject?> RetrospectivaCartolaAsync(int? ano)
    {
        try
        {
            var resp = await supabase.Rpc("retrospectiva_cartola", new Dictionary<string, object> { ["p_ano"] = ano! });
            return Newtonsoft.Json.Linq.JToken.Parse(string.IsNullOrWhiteSpace(resp?.Content) ? "null" : resp!.Content!) as Newtonsoft.Json.Linq.JObject;
        }
        catch { return null; }
    }

    /// <summary>Esquece as estatísticas guardadas (o admin, ao finalizar ou reabrir).</summary>
    public void EsquecerGuardadas()
    {
        guardadas.Clear();
        papelGuardado = null;
    }

    // As súmulas de PAPEL (Temporada), cruas: baixadas UMA vez e usadas por todos os anos (antes cada ano baixava
    // tudo de novo, em pedaços, um depois do outro). Guardadas o mesmo tempo que as estatísticas.
    private sealed record PapelBruto(List<TemporadaJogoDb> Jogos, List<TemporadaJogoAtletaDb> Linhas, Dictionary<Guid, AtletaDaFichaDb> Cadastro);
    private (DateTime Em, Task<PapelBruto> Pedido)? papelGuardado;

    private async Task<PapelBruto> PapelAsync()
    {
        if (papelGuardado is not { } g || DateTime.UtcNow - g.Em > Validade || g.Pedido.IsFaulted || g.Pedido.IsCanceled)
            papelGuardado = g = (DateTime.UtcNow, LerPapelAsync());
        try { return await g.Pedido; }
        catch { papelGuardado = null; throw; }
    }

    private async Task<PapelBruto> LerPapelAsync()
    {
        var jogos = new List<TemporadaJogoDb>();
        for (var de = 0; ; de += 1000)
        {
            var pagina = (await supabase.From<TemporadaJogoDb>().Order("id", Ordering.Ascending).Range(de, de + 999).Get()).Models;
            jogos.AddRange(pagina);
            if (pagina.Count < 1000) break;
        }
        if (jogos.Count == 0) return new(jogos, new(), new());

        // As linhas e o cadastro em pedaços, todos AO MESMO TEMPO.
        // O Supabase devolve no máximo 1000 linhas por pedido: antes, 150 jogos (~20 atletas cada) passavam disso e
        // o resto vinha cortado SEM aviso (faltavam súmulas do começo do ano nas listas e estatísticas).
        // Agora: blocos menores e, dentro de cada bloco, página por página até acabar.
        var linhas = (await Task.WhenAll(jogos.Select(j => (object)j.Id).Chunk(40).Select(LinhasDoBlocoAsync)))
            .SelectMany(x => x).ToList();
        var ids = linhas.Select(l => l.AtletaId).Distinct().Select(id => (object)id.ToString());
        var cadastro = (await Task.WhenAll(ids.Chunk(80).Select(async bloco =>
                (await supabase.From<AtletaDaFichaDb>().Filter("id", Operator.In, bloco.ToList()).Get()).Models)))
            .SelectMany(x => x).GroupBy(a => a.Id).ToDictionary(g => g.Key, g => g.First());
        return new(jogos, linhas, cadastro);
    }

    /// <summary>Todas as linhas (atleta por jogo) de um bloco de jogos de papel, página por página (1000 por vez).</summary>
    private async Task<List<TemporadaJogoAtletaDb>> LinhasDoBlocoAsync(object[] bloco)
    {
        const int Pagina = 1000;
        var todas = new List<TemporadaJogoAtletaDb>();
        for (var de = 0; ; de += Pagina)
        {
            var pagina = (await supabase.From<TemporadaJogoAtletaDb>()
                .Filter("jogo_id", Operator.In, bloco.ToList())
                .Order("jogo_id", Ordering.Ascending)
                .Order("atleta_id", Ordering.Ascending)
                .Range(de, de + Pagina - 1)
                .Get()).Models;
            todas.AddRange(pagina);
            if (pagina.Count < Pagina) break;
        }
        return todas;
    }

    /// <summary>Ano null = todas as temporadas. Guardado por uns minutos (não altere a tela devolvida).</summary>
    public async Task<TelaEstatisticas> CarregarAsync(int? ano)
    {
        var chave = ano ?? 0;
        if (!guardadas.TryGetValue(chave, out var g) || DateTime.UtcNow - g.Em > Validade || g.Pedido.IsFaulted || g.Pedido.IsCanceled)
            guardadas[chave] = g = (DateTime.UtcNow, LerAsync(ano));
        try
        {
            var tela = await g.Pedido;
            // Sem as súmulas de papel a tela está incompleta: não guarda, para a próxima vez tentar de novo
            if (tela.ErroPapel is not null) guardadas.Remove(chave);
            return tela;
        }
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
        // Antes o erro sumia em silêncio e a tela ficava sem o papel sem ninguém saber: agora ele aparece na tela.
        if (supabase.Auth.CurrentUser is not null)
        {
            try { await JuntarPapelAsync(tela, ano); }
            catch (Exception e)
            {
                tela.ErroPapel = e.Message;
                Console.Error.WriteLine($"Súmulas de papel não entraram nas estatísticas: {e}");
            }
        }

        tela.Jogos = tela.Jogos.OrderByDescending(j => j.DataHora ?? DateTimeOffset.MinValue).ToList();
        return tela;
    }

    /// <summary>Id de tela (Guid) de um jogo de papel, que no banco é um número.</summary>
    private static Guid IdDoPapel(long id) => new((int)(id & 0xFFFFFFFF), (short)(id >> 32), 0x7061, [0x70, 0x65, 0x6c, 0, 0, 0, 0, 1]);

    private async Task JuntarPapelAsync(TelaEstatisticas tela, int? ano)
    {
        // Os jogos de papel (baixados uma vez para todos os anos: PapelAsync), só os do ano escolhido
        var papel = await PapelAsync();
        var jogos = ano is { } esse ? papel.Jogos.Where(j => j.Data.Year == esse).ToList() : papel.Jogos;
        if (jogos.Count == 0) return;
        var doPeriodo = jogos.Select(j => j.Id).ToHashSet();
        var linhas = papel.Linhas.Where(l => doPeriodo.Contains(l.JogoId)).ToList();

        // Quem só jogou no papel não veio da função estatisticas: nome, foto e posições saem da tabela de atletas
        var naTela = tela.Atletas.Select(a => a.AtletaId).ToHashSet();
        var cadastro = papel.Cadastro.Where(kv => !naTela.Contains(kv.Key)).ToDictionary(kv => kv.Key, kv => kv.Value);
        var eu = Guid.TryParse(supabase.Auth.CurrentUser?.Id, out var u) ? u : (Guid?)null;
        var nomes = tela.Atletas.GroupBy(a => a.AtletaId).ToDictionary(g => g.Key, g => g.First().Nome);
        foreach (var a in cadastro.Values) nomes[a.Id] = a.Nome;

        // A data do último jogo de cada um no app (para saber se o último jogo dele foi no papel)
        var ultimoNoApp = new Dictionary<Guid, DateTimeOffset>();
        foreach (var j in tela.Jogos.Where(j => j.DataHora is not null))
            foreach (var q in j.QuemJogou)
                if (!ultimoNoApp.TryGetValue(q.AtletaId, out var d) || j.DataHora > d) ultimoNoApp[q.AtletaId] = j.DataHora!.Value;

        var ultimoNoPapel = new Dictionary<Guid, (DateTimeOffset Data, TemporadaJogoAtletaDb Linha)>();
        var porJogo = linhas.GroupBy(l => l.JogoId).ToDictionary(g => g.Key, g => g.ToList());
        var porAtleta = tela.Atletas.GroupBy(a => a.AtletaId).ToDictionary(g => g.Key, g => g.First());
        foreach (var jogo in jogos)
        {
            var doJogo = porJogo.TryGetValue(jogo.Id, out var dj) ? dj : new List<TemporadaJogoAtletaDb>();
            if (doJogo.Count == 0) continue;
            // Unspecified: se a data vier marcada como UTC, DateTimeOffset com -3h dá erro e o papel inteiro ficava de fora
            var data = new DateTimeOffset(DateTime.SpecifyKind(jogo.Data.Date, DateTimeKind.Unspecified), Brasilia);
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
                var a = porAtleta.GetValueOrDefault(l.AtletaId);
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
                    porAtleta[a.AtletaId] = a;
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

    /// <summary>
    /// A tela das LISTAS (artilharia, garçons, médias e cartões): a de sempre (app + papel jogo a jogo) com os
    /// números da Temporada do admin por cima (temporada_resumo: súmulas + jogos lançados + TOTAIS DIGITADOS).
    /// Sem isso as listas só contavam as súmulas jogo a jogo e perdiam o que foi digitado como total do ano.
    /// Ano null = a soma de todos os anos. Devolve uma cópia (a tela guardada não muda).
    /// </summary>
    public async Task<TelaEstatisticas> ListasAsync(int? ano)
    {
        var origem = await CarregarAsync(ano);
        var copia = new TelaEstatisticas
        {
            Anos = origem.Anos.ToList(),
            Jogos = origem.Jogos,
            Atletas = origem.Atletas.Select(a => new AtletaEstatistica
            {
                AtletaId = a.AtletaId, Nome = a.Nome, FotoUrl = a.FotoUrl, Posicoes = a.Posicoes, Ativo = a.Ativo,
                EuMesmo = a.EuMesmo, Jogos = a.Jogos, JogosApp = a.JogosApp, Vitorias = a.Vitorias, Empates = a.Empates,
                Derrotas = a.Derrotas, Lances = new Dictionary<string, int>(a.Lances), Ultimo = a.Ultimo
            }).ToList()
        };

        // O resumo da Temporada de cada ano do período, somado por atleta
        var anos = ano is { } esse ? new List<int> { esse } : origem.Anos.ToList();
        if (ano is null)
        {
            // Geral: também os anos que só têm totais digitados (sem nenhuma súmula)
            try
            {
                var cfg = (await supabase.From<TemporadaConfigDb>().Range(0, 999).Get()).Models;
                anos = anos.Union(cfg.Select(c => c.Ano)).Distinct().ToList();
            }
            catch (Exception) { /* fica com os anos das súmulas */ }
        }
        List<ResumoTemporada>[] porAno;
        try { porAno = await Task.WhenAll(anos.Select(temporada.ResumoAsync)); }
        catch (Exception) { return copia; /* sem o resumo: fica o que veio das súmulas */ }
        var resumo = porAno.SelectMany(x => x).GroupBy(r => r.AtletaId).ToDictionary(g => g.Key, g => new ResumoTemporada
        {
            AtletaId = g.Key, Nome = g.First().Nome, Jogos = g.Sum(r => r.Jogos), Gols = g.Sum(r => r.Gols),
            Assistencias = g.Sum(r => r.Assistencias), GolsContra = g.Sum(r => r.GolsContra),
            Amarelos = g.Sum(r => r.Amarelos), Azuis = g.Sum(r => r.Azuis), Vermelhos = g.Sum(r => r.Vermelhos)
        });
        if (resumo.Count == 0) return copia;

        // Quem só aparece nos totais digitados: nome, foto e posições saem da tabela de atletas
        var porAtleta = copia.Atletas.GroupBy(a => a.AtletaId).ToDictionary(g => g.Key, g => g.First());
        var faltam = resumo.Keys.Where(id => !porAtleta.ContainsKey(id)).Select(id => (object)id.ToString()).ToList();
        var cadastro = new Dictionary<Guid, AtletaDaFichaDb>();
        try
        {
            cadastro = (await Task.WhenAll(faltam.Chunk(80).Select(async bloco =>
                    (await supabase.From<AtletaDaFichaDb>().Filter("id", Operator.In, bloco.ToList()).Get()).Models)))
                .SelectMany(x => x).GroupBy(a => a.Id).ToDictionary(g => g.Key, g => g.First());
        }
        catch (Exception) { /* sem foto */ }
        var eu = Guid.TryParse(supabase.Auth.CurrentUser?.Id, out var u) ? u : (Guid?)null;

        foreach (var r in resumo.Values)
        {
            if (!porAtleta.TryGetValue(r.AtletaId, out var a))
            {
                var c = cadastro.GetValueOrDefault(r.AtletaId);
                a = new AtletaEstatistica
                {
                    AtletaId = r.AtletaId,
                    Nome = c?.Nome ?? r.Nome,
                    FotoUrl = c?.FotoUrl,
                    Posicoes = (c?.Posicoes ?? new()).Select(PosicoesAtleta.Sigla).Where(s => s != "").Distinct().ToList(),
                    Ativo = c?.Ativo ?? true,
                    EuMesmo = eu is not null && c?.UsuarioId == eu
                };
                copia.Atletas.Add(a);
                porAtleta[a.AtletaId] = a;
            }
            // O resumo já inclui as súmulas: fica o maior (se uma parte do resumo falhar, não perde o que já tinha)
            a.Jogos = Math.Max(a.Jogos, r.Jogos);
            foreach (var (chave, n) in new[]
                     {
                         (LancesSumula.Gol, r.Gols), (LancesSumula.Assistencia, r.Assistencias), (LancesSumula.GolContra, r.GolsContra),
                         (LancesSumula.Amarelo, r.Amarelos), (LancesSumula.Azul, r.Azuis), (LancesSumula.Vermelho, r.Vermelhos),
                     })
                if (n > a.Lance(chave)) a.Lances[chave] = n;
        }
        return copia;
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
