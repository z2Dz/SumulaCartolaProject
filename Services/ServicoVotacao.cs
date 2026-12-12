using System.Globalization;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;

namespace SumulaCartolaProject.Servicos;

/// <summary>As medalhas de todo mundo, já calculadas (guardado por uns minutos).</summary>
public sealed class QuadroDeMedalhas(TelaEstatisticas tela, IReadOnlyList<PremioDaVotacao> premios, IReadOnlySet<string> ligadas,
    IReadOnlyDictionary<Guid, List<string>> vitrines)
{
    private readonly Dictionary<Guid, List<Conquista>> calculadas = new();

    /// <summary>As vitórias na votação pós-jogo (todas as partidas fechadas): a retrospectiva conta por categoria.</summary>
    public IReadOnlyList<PremioDaVotacao> Premios => premios;

    /// <summary>Todas as medalhas do atleta (ganhas e não).</summary>
    public List<Conquista> De(Guid atletaId)
    {
        if (!calculadas.TryGetValue(atletaId, out var lista))
            calculadas[atletaId] = lista = CalculoDeConquistas.Calcular(atletaId, tela, premios, ligadas);
        return lista;
    }

    /// <summary>A escolha do dono (null = nunca escolheu).</summary>
    public IReadOnlyList<string>? Escolhidas(Guid atletaId) => vitrines.TryGetValue(atletaId, out var v) ? v : null;

    /// <summary>As medalhas que aparecem na carta.</summary>
    public List<Conquista> VitrineDe(Guid atletaId) => Vitrine.Mostrar(De(atletaId), Escolhidas(atletaId));
}

/// <summary>
/// A VOTAÇÃO PÓS-JOGO e as MEDALHAS (migração 0014, trazidas do Rivvals). Sem a 0014 no banco, a votação não
/// aparece e as medalhas saem só dos números das Estatísticas.
/// </summary>
public class ServicoVotacao(Supabase.Client supabase, ServicoEstatisticas estatisticas)
{
    private static readonly TimeSpan Validade = TimeSpan.FromMinutes(3);   // como as Estatísticas
    private (DateTime Em, Task<QuadroDeMedalhas> Pedido)? quadro;

    public void EsquecerGuardados() => quadro = null;

    // ---------- A votação do último jogo ----------

    /// <summary>A votação agora (null = nenhuma, ou a 0014 ainda não rodou). Sempre busca na hora.</summary>
    public async Task<VotacaoDoJogo?> AtualAsync()
    {
        JObject? o;
        try { o = await Ler("votacao_atual", new()) as JObject; }
        catch (Exception) { return null; }
        if (o is null) return null;

        var categorias = new List<CategoriaVotada>();
        foreach (var c in o["categorias"] as JArray ?? new JArray())
        {
            if (CategoriasDeVoto.Achar((string?)c["chave"]) is not { } cat) continue;
            categorias.Add(new CategoriaVotada(cat, Id(c["meu_voto"]), Inteiro(c["votos"]),
                (c["vencedores"] as JArray ?? new JArray()).Select(v => new VencedorDoVoto(
                    Id(v["atleta_id"]) ?? Guid.Empty, (string?)v["nome"] ?? "", Texto(v["foto_url"]), Inteiro(v["votos"]))).ToList()));
        }
        if (categorias.Count == 0) return null;

        return new VotacaoDoJogo(
            Id(o["partida_id"]) ?? Guid.Empty,
            Data(o["data_hora"]) ?? DateTimeOffset.Now,
            o["aberta"]?.Type == JTokenType.Boolean && (bool)o["aberta"]!,
            Data(o["fecha_em"]),
            o["posso_votar"]?.Type == JTokenType.Boolean && (bool)o["posso_votar"]!,
            o["jogou"]?.Type == JTokenType.Boolean && (bool)o["jogou"]!,
            Inteiro(o["votantes"]),
            (o["candidatos"] as JArray ?? new JArray()).Select(a => new CandidatoDoVoto(
                Id(a["atleta_id"]) ?? Guid.Empty, (string?)a["nome"] ?? "", Texto(a["foto_url"]),
                (a["posicoes"] as JArray ?? new JArray()).Select(x => (string?)x ?? "").Where(x => x != "").ToList())).ToList(),
            categorias);
    }

    /// <summary>Vota (ou troca); atleta null = desfaz. Devolve o problema em texto, ou null se deu certo.</summary>
    public async Task<string?> VotarAsync(Guid partida, string categoria, Guid? atleta)
    {
        try
        {
            await supabase.Rpc("votar", new Dictionary<string, object?>
            {
                ["p_partida"] = partida, ["p_categoria"] = categoria, ["p_atleta"] = atleta
            });
            return null;
        }
        catch (Exception ex) { return Traduzir(ex); }
    }

    // ---------- As categorias ligadas (admin) ----------

    public async Task<HashSet<string>> CategoriasLigadasAsync()
    {
        try
        {
            return (await Ler("votacao_categorias", new()) as JArray ?? new JArray())
                .Select(x => (string?)x).OfType<string>().ToHashSet();
        }
        catch (Exception) { return new() { CategoriasDeVoto.Craque }; }
    }

    /// <summary>Salva as ligadas. Devolve o problema em texto, ou null se deu certo.</summary>
    public async Task<string?> SalvarCategoriasAsync(IEnumerable<string> ligadas)
    {
        try
        {
            await supabase.Rpc("salvar_votacao_categorias", new Dictionary<string, object> { ["p_categorias"] = ligadas.ToArray() });
            EsquecerGuardados();
            return null;
        }
        catch (Exception ex) { return Traduzir(ex); }
    }

    // ---------- As medalhas ----------

    /// <summary>As medalhas de todo mundo. Guardado 3 minutos.</summary>
    public async Task<QuadroDeMedalhas> MedalhasAsync()
    {
        if (quadro is not { } q || DateTime.UtcNow - q.Em > Validade || q.Pedido.IsFaulted || q.Pedido.IsCanceled)
            quadro = q = (DateTime.UtcNow, MontarQuadroAsync());
        try { return await q.Pedido; }
        catch { quadro = null; throw; }
    }

    private async Task<QuadroDeMedalhas> MontarQuadroAsync()
    {
        var tTela = estatisticas.CarregarAsync(null);
        var tPremios = PremiosAsync();
        var tLigadas = CategoriasLigadasAsync();
        var tVitrines = VitrinesAsync();
        await Task.WhenAll(tTela, tPremios, tLigadas, tVitrines);
        return new QuadroDeMedalhas(tTela.Result, tPremios.Result, tLigadas.Result, tVitrines.Result);
    }

    private async Task<List<PremioDaVotacao>> PremiosAsync()
    {
        try
        {
            return (await Ler("votacao_premios", new()) as JArray ?? new JArray())
                .Select(p => (Id(p["partida_id"]), Data(p["data_hora"]), (string?)p["categoria"], Id(p["atleta_id"])))
                .Where(p => p.Item1 is not null && p.Item2 is not null && p.Item3 is not null && p.Item4 is not null)
                .Select(p => new PremioDaVotacao(p.Item1!.Value, p.Item2!.Value, p.Item3!, p.Item4!.Value)).ToList();
        }
        catch (Exception) { return new(); }
    }

    private async Task<Dictionary<Guid, List<string>>> VitrinesAsync()
    {
        try
        {
            var r = new Dictionary<Guid, List<string>>();
            if (await Ler("vitrines_de_medalhas", new()) is JObject o)
                foreach (var p in o.Properties())
                    if (Guid.TryParse(p.Name, out var id))
                        r[id] = (p.Value as JArray ?? new JArray()).Select(x => (string?)x).OfType<string>().ToList();
            return r;
        }
        catch (Exception) { return new(); }
    }

    /// <summary>Salva as medalhas da carta (a ordem é a da lista). Devolve o problema, ou null.</summary>
    public async Task<string?> SalvarVitrineAsync(IReadOnlyList<string> chaves)
    {
        try
        {
            await supabase.Rpc("salvar_vitrine", new Dictionary<string, object> { ["p_chaves"] = chaves.ToArray() });
            EsquecerGuardados();
            return null;
        }
        catch (Exception ex) { return Traduzir(ex); }
    }

    // ---------- Ajudantes ----------

    private async Task<JToken?> Ler(string funcao, Dictionary<string, object> parametros)
    {
        var resp = await supabase.Rpc(funcao, parametros);
        var texto = string.IsNullOrWhiteSpace(resp?.Content) ? "null" : resp!.Content!;
        using var leitor = new JsonTextReader(new StringReader(texto)) { DateParseHandling = DateParseHandling.None };
        return JToken.Load(leitor);
    }

    // O texto do "raise exception" do banco, ou um aviso de que falta a migração.
    private static string Traduzir(Exception ex)
    {
        var m = ex.Message;
        if (m.Contains("Could not find the function", StringComparison.OrdinalIgnoreCase) || m.Contains("PGRST202"))
            return "A votação ainda não foi ativada. Peça ao admin para rodar a migração 0014.";
        foreach (var conhecida in new[]
                 {
                     "Sua conta ainda não está ligada a um atleta.", "A votação deste jogo já fechou.", "Essa votação não está ligada.",
                     "Só quem jogou vota.", "Não dá para votar em você mesmo.", "Esse atleta não jogou.", "Só o admin escolhe as votações.",
                     "Escolha até 3 medalhas.", "Medalha repetida.", "Medalha desconhecida.", "Entre na sua conta."
                 })
            if (m.Contains(conhecida)) return conhecida;
        return "Não deu certo. Confira a internet e tente de novo.";
    }

    private static Guid? Id(JToken? t) => t is null || t.Type == JTokenType.Null ? null : Guid.TryParse((string?)t, out var g) ? g : null;
    private static string? Texto(JToken? t) => t is null || t.Type == JTokenType.Null ? null : (string?)t;
    private static int Inteiro(JToken? t) => t is null || t.Type == JTokenType.Null ? 0 : (int)Math.Round((double)t);
    private static DateTimeOffset? Data(JToken? t) =>
        t is null || t.Type == JTokenType.Null ? null
        : DateTimeOffset.TryParse((string?)t, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d.ToOffset(TimeSpan.FromHours(-3)) : null;
}
