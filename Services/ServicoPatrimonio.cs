using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;

namespace SumulaCartolaProject.Servicos;

/// <summary>
/// O patrimônio de todo mundo (Models/Patrimonio, igual ao Rivvals): lê quem cada um escalou em cada rodada
/// (patrimonio_escalacoes, migração 0011) e soma a variação de preço dos atletas (o elenco do ServicoMercado).
/// Sem a migração 0011 no banco, todo mundo fica com o patrimônio inicial (o app continua funcionando).
/// </summary>
public class ServicoPatrimonio(Supabase.Client supabase)
{
    private Dictionary<string, Patrimonio.Resumo>? cache;
    private DateTime cacheEm;
    private static readonly TimeSpan Validade = TimeSpan.FromMinutes(2);   // como o elenco (ServicoMercado)

    /// <summary>O patrimônio de cada pessoa (id do usuário). Quem nunca teve rodada não aparece: use Do().</summary>
    public async Task<Dictionary<string, Patrimonio.Resumo>> CarregarAsync(IReadOnlyList<AtletaEscalavel> elenco, bool deNovo = false)
    {
        if (cache is not null && !deNovo && DateTime.UtcNow - cacheEm <= Validade) return cache;
        cacheEm = DateTime.UtcNow;
        var escalacoes = new List<Patrimonio.EscalacaoDaRodada>();
        try
        {
            var resp = await supabase.Rpc("patrimonio_escalacoes", new Dictionary<string, object>());
            foreach (var t in JToken.Parse(string.IsNullOrWhiteSpace(resp?.Content) ? "[]" : resp!.Content!) as JArray ?? new JArray())
            {
                var usuario = (string?)t["usuario_id"];
                var partida = (string?)t["partida_id"];
                if (usuario is null || partida is null) continue;
                var atletas = (t["atletas"] as JArray ?? new JArray()).Select(x => (string?)x).OfType<string>().ToList();
                escalacoes.Add(new(usuario, partida, atletas, (string?)t["tecnico_id"]));
            }
        }
        catch (Exception)
        {
            return cache = new();   // sem a 0011: todo mundo no patrimônio inicial
        }

        var porId = elenco.GroupBy(a => a.Id).ToDictionary(g => g.Key, g => g.First());
        decimal Variacao(string atleta, string partida) =>
            porId.TryGetValue(atleta, out var a) && a.VariacaoPorPartida?.TryGetValue(partida, out var v) == true ? v : 0m;
        return cache = Patrimonio.Calcular(escalacoes, Variacao);
    }

    public static Patrimonio.Resumo Do(Dictionary<string, Patrimonio.Resumo> todos, string? usuarioId) =>
        usuarioId is not null && todos.TryGetValue(usuarioId, out var r) ? r : Patrimonio.Resumo.Novo;
}
