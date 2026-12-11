using System.Globalization;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;

namespace SumulaCartolaProject.Servicos;

/// <summary>Erro ao carregar as estatísticas, com texto pronto para mostrar.</summary>
public class ErroEstatisticasException(string mensagem) : Exception(mensagem);

/// <summary>Tela de Estatísticas: uma chamada à função estatisticas (migração 0003).</summary>
public class ServicoEstatisticas(Supabase.Client supabase)
{
    // Horário de Brasília (sem horário de verão desde 2019). O ano do filtro também é o de Brasília.
    private static readonly TimeSpan Brasilia = TimeSpan.FromHours(-3);

    /// <summary>Ano null = todas as temporadas.</summary>
    public async Task<TelaEstatisticas> CarregarAsync(int? ano)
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

        return tela;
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
