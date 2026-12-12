using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;

namespace SumulaCartolaProject.Servicos;

/// <summary>Falha ao gravar o escudo com mensagem própria para mostrar ao usuário.</summary>
public class EscudoNaoGravadoException(string mensagem) : Exception(mensagem);

public class ServicoPerfil
{
    private readonly Supabase.Client _supabase;
    private readonly ProvedorEstadoAutenticacao _provedor;

    public ServicoPerfil(Supabase.Client supabase, ProvedorEstadoAutenticacao provedor)
    {
        _supabase = supabase;
        _provedor = provedor;
    }

    /// <summary>Grava o escudo do usuário logado (função salvar_escudo, migração 07).</summary>
    public async Task SalvarEscudoAsync(EscudoConfig escudo)
    {
        var resp = await _supabase.Rpc("salvar_escudo", new Dictionary<string, object>
        {
            ["p_escudo"] = escudo.ParaDicionario()
        });

        // A função devolve o JSON gravado. Se vier legível, confere as cores; se não vier, segue em frente.
        JObject? gravado = null;
        try { gravado = JToken.Parse(resp?.Content ?? "null") as JObject; } catch { }

        if (gravado is not null)
        {
            foreach (var chave in new[] { "cor1", "cor2", "cor_borda", "cor_simbolo" })
            {
                var enviado = escudo.ParaDicionario()[chave]?.ToString();
                var voltou = gravado[chave]?.ToString();
                if (!string.Equals(enviado, voltou, StringComparison.OrdinalIgnoreCase))
                    throw new EscudoNaoGravadoException($"O banco gravou a cor '{chave}' diferente da enviada ({voltou}).");
            }
        }

        // Cores individuais (faixa, coroa e cada elemento) vão numa função à parte (migração 05),
        // para não depender de salvar_escudo conhecer esses campos.
        var temCorPropria = escudo.CorFaixa is not null || escudo.CorCoroa is not null
                            || (escudo.Simbolos?.Any(x => x.Cor is not null) ?? false);
        try
        {
            await _supabase.Rpc("salvar_escudo_cores", new Dictionary<string, object>
            {
                ["p_cores"] = escudo.CoresParaDicionario()
            });
        }
        catch (Exception ex) when (temCorPropria)
        {
            throw new EscudoNaoGravadoException(
                "O escudo foi salvo, mas as cores individuais não. Rode a migração 05_escudo_cores_nome.sql no Supabase. (" + ex.Message + ")");
        }
        catch { /* sem cor própria e função ainda não criada: nada a gravar */ }

        _provedor.Atualizar();   // recarrega o perfil para o cabeçalho mostrar o novo escudo
    }

    /// <summary>
    /// Atleta vinculado à conta logada, com os números das partidas finalizadas (função meu_atleta, migração 0002).
    /// Devolve null se a conta não tem atleta ou se a migração ainda não foi aplicada.
    /// </summary>
    /// <summary>
    /// Escolhe (ou tira, com null) a silhueta do jogador vinculado à conta (migração 0006).
    /// Devolve null se deu certo, ou o texto do erro.
    /// </summary>
    public async Task<string?> DefinirMinhaSilhuetaAsync(string? fotoUrl)
    {
        try
        {
            await _supabase.Rpc("definir_minha_silhueta", new Dictionary<string, object> { ["p_foto_url"] = fotoUrl! });
            EsquecerMeuAtleta();
            return null;
        }
        catch (Exception ex)
        {
            try
            {
                var msg = (string?)JObject.Parse(ex.Message)["message"];
                if (!string.IsNullOrWhiteSpace(msg))
                    return msg.Contains("definir_minha_silhueta") ? "A escolha de silhueta ainda não foi ativada. Peça ao admin para rodar a migração 0006." : msg;
            }
            catch { }
            return "Não foi possível salvar a silhueta. Tente de novo.";
        }
    }

    // O meu_atleta guardado por 3 minutos (por conta): o Início e o Perfil pedem toda vez que abrem.
    // Pedidos ao mesmo tempo dividem a mesma tarefa. Esquecido ao trocar a silhueta (e ao trocar de conta: outra chave).
    private static readonly TimeSpan ValidadeMeuAtleta = TimeSpan.FromMinutes(3);
    private (string? Conta, DateTime Quando, Task<MeuAtleta?> Tarefa)? _meuAtletaGuardado;

    public void EsquecerMeuAtleta() => _meuAtletaGuardado = null;

    public async Task<MeuAtleta?> MeuAtletaAsync()
    {
        // Cada tela recebe a sua cópia: o Início troca os Totais pelos de todas as súmulas, e isso não pode vazar para o cache.
        var m = await MeuAtletaGuardadoAsync();
        return m is null ? null : new MeuAtleta { Id = m.Id, Nome = m.Nome, FotoUrl = m.FotoUrl, Posicoes = [.. m.Posicoes], Totais = m.Totais };   // o Início troca o objeto Totais inteiro, não mexe dentro dele
    }

    private Task<MeuAtleta?> MeuAtletaGuardadoAsync()
    {
        var conta = _supabase.Auth.CurrentUser?.Id;
        if (_meuAtletaGuardado is { } g && g.Conta == conta && DateTime.UtcNow - g.Quando < ValidadeMeuAtleta
            && !(g.Tarefa.IsCompleted && g.Tarefa.Result is null))   // sem atleta (ou falhou): pergunta de novo
            return g.Tarefa;
        var tarefa = LerMeuAtletaAsync();
        _meuAtletaGuardado = (conta, DateTime.UtcNow, tarefa);
        return tarefa;
    }

    private async Task<MeuAtleta?> LerMeuAtletaAsync()
    {
        JObject? t;
        try
        {
            var resp = await _supabase.Rpc("meu_atleta", new Dictionary<string, object>());
            t = JToken.Parse(string.IsNullOrWhiteSpace(resp?.Content) ? "null" : resp!.Content!) as JObject;
        }
        catch { return null; }
        if (t is null) return null;

        var tot = t["totais"] as JObject ?? new JObject();
        int N(string chave) => tot[chave]?.Type is JTokenType.Integer or JTokenType.Float ? (int)tot[chave]! : 0;

        return new MeuAtleta
        {
            Id = Guid.Parse((string)t["id"]!),
            Nome = (string?)t["nome"] ?? "",
            FotoUrl = t["foto_url"]?.Type == JTokenType.Null ? null : (string?)t["foto_url"],
            Posicoes = (t["posicoes"] as JArray ?? new JArray())
                .Select(x => PosicoesAtleta.Sigla((string?)x)).Where(s => s != "").Distinct().ToList(),
            Totais = new TotaisAtleta
            {
                Jogos = N("jogos"), Vitorias = N("vitorias"), Empates = N("empates"), Derrotas = N("derrotas"),
                Gols = N("gols"), Assistencias = N("assistencias"), Desarmes = N("desarmes"), Defesas = N("defesas"),
                Amarelos = N("amarelos"), Azuis = N("azuis"), Vermelhos = N("vermelhos")
            }
        };
    }

    /// <summary>Troca o nome do time do usuário logado (função salvar_nome_time, migração 05).</summary>
    public async Task SalvarNomeTimeAsync(string nome)
    {
        await _supabase.Rpc("salvar_nome_time", new Dictionary<string, object> { ["p_nome"] = nome.Trim() });
        _provedor.Atualizar();   // recarrega o perfil: cabeçalho, ranking e menu mostram o nome novo
    }
}