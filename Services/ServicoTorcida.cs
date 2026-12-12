using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;

namespace SumulaCartolaProject.Servicos;

public class ErroTorcidaException(string mensagem) : Exception(mensagem);

public record PersonalizacaoClube(ClubeConfig Clube, CardsConfig Cards);

/// <summary>
/// Torcida, conquistas e personalização do clube (funções da migração 15).
/// Guarda o último resumo carregado em Cache para as telas não precisarem pedir de novo.
/// </summary>
public class ServicoTorcida(Supabase.Client supabase)
{
    public ResumoTorcida? Cache { get; private set; }

    /// <summary>Disparado quando o resumo muda (o menu lateral usa para mostrar coroa e estrelas).</summary>
    public event Action? Mudou;

    /// <summary>
    /// Lê o resumo. As rodadas são fechadas pelo banco quando o admin finaliza a partida (gatilho), então as telas
    /// só leem (migração 0013: com muita gente abrindo o app junto, recalcular aqui derrubava o banco).
    /// Com sincronizar, pede antes o recálculo do seu time (o banco segura em no máximo uma vez a cada 5 minutos).
    /// </summary>
    public async Task<ResumoTorcida> CarregarAsync(bool sincronizar = false)
    {
        var funcao = sincronizar ? "torcida_sincronizar" : "minha_torcida";
        try
        {
            var resp = await supabase.Rpc(funcao, new Dictionary<string, object>());
            var r = JsonConvert.DeserializeObject<ResumoTorcida>(resp?.Content ?? "{}") ?? new ResumoTorcida();
            r.Clube ??= new ClubeConfig();
            Cache = r;
            Mudou?.Invoke();
            return r;
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, funcao)); }
    }

    /// <summary>
    /// Só o admin (botão "Recalcular pontos"): refaz os pontos guardados de todas as partidas e a torcida de todos
    /// os times (recalcular_tudo, migração 0013). Devolve um texto para mostrar.
    /// </summary>
    public async Task<string> RecalcularTudoAsync()
    {
        try
        {
            var resp = await supabase.Rpc("recalcular_tudo", new Dictionary<string, object>());
            var r = Newtonsoft.Json.Linq.JObject.Parse(string.IsNullOrWhiteSpace(resp?.Content) ? "{}" : resp!.Content!);
            EsquecerGuardados();
            return $"Pontos recalculados: {(int?)r["partidas"] ?? 0} partidas e {(int?)r["times"] ?? 0} times.";
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, "recalcular_tudo")); }
    }

    /// <summary>Usado antes de salvar uma nova escalação: trava as rodadas já finalizadas com a escalação antiga.</summary>
    public async Task SincronizarSilenciosoAsync()
    {
        try { await CarregarAsync(true); } catch { }
    }

    public async Task<ClubeConfig> SalvarClubeAsync(ClubeConfig clube)
    {
        try
        {
            var resp = await supabase.Rpc("salvar_clube", new Dictionary<string, object> { ["p_dados"] = clube.ParaDicionario() });
            var salvo = JsonConvert.DeserializeObject<ClubeConfig>(resp?.Content ?? "{}") ?? clube;
            if (Cache is not null) Cache.Clube = salvo;
            Mudou?.Invoke();
            return salvo;
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, "salvar_clube")); }
    }

    /// <summary>Ranking geral (rodada nula) ou só os pontos de uma rodada (partidas.numero_rodada).</summary>
    // O ranking e as rodadas ficam guardados 1 minuto (mesmo motivo do ServicoMercado: todo mundo abrindo junto)
    private static readonly TimeSpan ValidadeRanking = TimeSpan.FromMinutes(1);
    private readonly Dictionary<int, (DateTime Em, List<LinhaRankingClube> Linhas)> rankingGuardado = new();
    private (DateTime Em, List<int> Lista)? rodadasGuardadas;

    /// <summary>Esquece o ranking guardado (o admin, ao finalizar, reabrir ou recalcular).</summary>
    public void EsquecerGuardados()
    {
        rankingGuardado.Clear();
        rodadasGuardadas = null;
    }

    public async Task<List<LinhaRankingClube>> RankingAsync(int? rodada = null)
    {
        var chave = rodada ?? 0;
        if (rankingGuardado.TryGetValue(chave, out var g) && DateTime.UtcNow - g.Em <= ValidadeRanking)
            return new List<LinhaRankingClube>(g.Linhas);
        var linhas = await LerRankingAsync(rodada);
        rankingGuardado[chave] = (DateTime.UtcNow, linhas);
        return new List<LinhaRankingClube>(linhas);
    }

    private async Task<List<LinhaRankingClube>> LerRankingAsync(int? rodada)
    {
        try
        {
            var args = new Dictionary<string, object>();
            if (rodada is { } r) args["p_rodada"] = r;
            var resp = await supabase.Rpc("ranking_clubes", args);
            return JsonConvert.DeserializeObject<List<LinhaRankingClube>>(resp?.Content ?? "[]") ?? new();
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, "ranking_clubes")); }
    }

    /// <summary>Números das rodadas que já têm pontos válidos, da mais recente para a mais antiga (seletor do ranking).</summary>
    public async Task<List<int>> RodadasDoRankingAsync()
    {
        if (rodadasGuardadas is { } g && DateTime.UtcNow - g.Em <= ValidadeRanking) return new List<int>(g.Lista);
        var lista = await LerRodadasDoRankingAsync();
        rodadasGuardadas = (DateTime.UtcNow, lista);
        return new List<int>(lista);
    }

    private async Task<List<int>> LerRodadasDoRankingAsync()
    {
        try
        {
            var resp = await supabase.Rpc("ranking_rodadas", new Dictionary<string, object>());
            return JsonConvert.DeserializeObject<List<int>>(resp?.Content ?? "[]") ?? new();
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, "ranking_rodadas")); }
    }

    /// <summary>Moldura de cada cartão (todos, por posição e individual). Guardada à parte do clube (migração 32).</summary>
    public CardsConfig? CardsCache { get; private set; }

    public async Task<CardsConfig> CarregarCardsAsync()
    {
        try
        {
            var resp = await supabase.Rpc("meus_cards", new Dictionary<string, object>());
            var c = JsonConvert.DeserializeObject<CardsConfig>(resp?.Content ?? "{}") ?? new CardsConfig();
            CardsCache = c;
            return c;
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, "meus_cards")); }
    }

    public async Task<CardsConfig> SalvarCardsAsync(CardsConfig cards)
    {
        try
        {
            var resp = await supabase.Rpc("salvar_cards", new Dictionary<string, object> { ["p_dados"] = cards.ParaDicionario() });
            var salvo = JsonConvert.DeserializeObject<CardsConfig>(resp?.Content ?? "{}") ?? cards;
            CardsCache = salvo;
            return salvo;
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, "salvar_cards")); }
    }

    /// <summary>Personalização do campo de outro time (clube + moldura dos cartões), para o ranking. Migração 33.</summary>
    public async Task<PersonalizacaoClube> PersonalizacaoDeAsync(string usuarioId)
    {
        try
        {
            var resp = await supabase.Rpc("personalizacao_do_usuario", new Dictionary<string, object> { ["p_usuario"] = usuarioId });
            var o = JObject.Parse(string.IsNullOrWhiteSpace(resp?.Content) ? "{}" : resp.Content);
            return new PersonalizacaoClube(
                o["clube"]?.ToObject<ClubeConfig>() ?? new ClubeConfig(),
                o["cards"]?.ToObject<CardsConfig>() ?? new CardsConfig());
        }
        catch (Exception ex) { throw new ErroTorcidaException(Traduzir(ex.Message, "personalizacao_do_usuario")); }
    }

    private static string Traduzir(string bruto, string funcao)
    {
        var texto = bruto;
        try
        {
            var msg = (string?)JObject.Parse(bruto)["message"];
            if (!string.IsNullOrWhiteSpace(msg)) texto = msg;
        }
        catch { }

        if (texto.Contains(funcao, StringComparison.OrdinalIgnoreCase)
            && (texto.Contains("not find", StringComparison.OrdinalIgnoreCase) || texto.Contains("does not exist", StringComparison.OrdinalIgnoreCase)))
            return "A função " + funcao + " não existe no banco. Rode o arquivo " + (funcao is "meus_cards" or "salvar_cards" ? "32_cards.sql" : funcao == "recalcular_tudo" ? "supabase/migrations/0013_desempenho.sql" : funcao is "ranking_clubes" or "ranking_rodadas" ? "ranking_por_rodada.sql" : funcao == "personalizacao_do_usuario" ? "33_personalizacao_ranking.sql" : "15_torcida.sql") + " no SQL Editor do Supabase.";
        return texto;
    }
}