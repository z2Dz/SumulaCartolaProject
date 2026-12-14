using System.Globalization;
using Microsoft.JSInterop;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using SumulaCartolaProject.Models;

namespace SumulaCartolaProject.Servicos;

/// <summary>Erro de negócio com texto pronto para mostrar ao admin.</summary>
public class ErroAdminException(string mensagem) : Exception(mensagem);

/// <summary>Resultado de iniciar_nova_rodada: se as escalações foram resetadas e o texto pronto para mostrar.</summary>
public record ResultadoNovaRodada(bool Resetou, string Mensagem);

/// <summary>
/// Partidas, atletas, ordem de chegada e súmula. Tudo passa por funções RPC do banco (migração 09),
/// que conferem se o usuário é admin por dentro. Esconder a tela não é a proteção; o banco é.
/// </summary>
public class ServicoSumula(Supabase.Client supabase, IJSRuntime js)
{
    private const string BucketFotos = "fotos-atletas";
    private TimeSpan? _fuso;

    // ----- Leitura -----
    public async Task<List<PartidaResumo>> ListarPartidasAsync()
    {
        var fuso = await FusoAsync();
        var lista = (await ChamarArrayAsync("admin_partidas")).Select(t => new PartidaResumo
        {
            Id = Guid.Parse((string)t["id"]!),
            Rodada = Inteiro(t["rodada"]),
            DataHora = DataOuNulo(t["data_hora"], fuso),
            Status = (string?)t["status"] ?? "agendada",
            PlacarVermelho = Inteiro(t["placar_casa"]),
            PlacarAmarelo = Inteiro(t["placar_visitante"]),
            NaChegada = Inteiro(t["n_chegada"]) ?? 0,
            NaSumula = Inteiro(t["n_sumula"]) ?? 0
        }).ToList();

        // Totais de gols e cartões (migração 17). Se a função ainda não existe, os totais ficam em zero.
        try
        {
            foreach (var t in await ChamarArrayAsync("admin_partidas_totais"))
            {
                var id = Guid.Parse((string)t["partida_id"]!);
                var p = lista.FirstOrDefault(x => x.Id == id);
                if (p is null) continue;
                p.Gols = Inteiro(t["gols"]) ?? 0;
                p.Amarelos = Inteiro(t["amarelos"]) ?? 0;
                p.Azuis = Inteiro(t["azuis"]) ?? 0;
                p.Vermelhos = Inteiro(t["vermelhos"]) ?? 0;
            }
        }
        catch (ErroAdminException) { }

        return lista;
    }

    /// <summary>Gols e cartões por temporada, mês e atleta (função admin_historico, migração 16).</summary>
    public async Task<List<HistoricoLinha>> ObterHistoricoAsync() =>
        (await ChamarArrayAsync("admin_historico")).Select(t => new HistoricoLinha
        {
            Ano = Inteiro(t["ano"]) ?? 0,
            Mes = Inteiro(t["mes"]) ?? 0,
            AtletaId = Guid.Parse((string)t["atleta_id"]!),
            Nome = (string?)t["nome"] ?? "",
            Jogos = Inteiro(t["jogos"]) ?? 0,
            Gols = Inteiro(t["gols"]) ?? 0,
            Amarelos = Inteiro(t["amarelos"]) ?? 0,
            Azuis = Inteiro(t["azuis"]) ?? 0,
            Vermelhos = Inteiro(t["vermelhos"]) ?? 0,
            PartidasMes = Inteiro(t["partidas_mes"]) ?? 0
        }).ToList();

    public async Task<List<AtletaResumo>> ListarAtletasAsync() =>
        (await ChamarArrayAsync("admin_atletas")).Select(LerAtleta<AtletaResumo>).ToList();

    /// <summary>Todos os atletas, ativos e inativos (função admin_atletas_todos, migração 36).</summary>
    public async Task<List<AtletaResumo>> ListarAtletasTodosAsync() =>
        (await ChamarArrayAsync("admin_atletas_todos")).Select(LerAtleta<AtletaResumo>).ToList();

    /// <summary>Time de cada técnico (TimePelada.Vermelho / Amarelo), função tecnicos_times (sql/tecnico_time.sql).
    /// Sem a função no banco devolve vazio (o app segue sem time definido).</summary>
    public async Task<Dictionary<Guid, string>> ObterTimesTecnicosAsync()
    {
        var times = new Dictionary<Guid, string>();
        JArray arr;
        try { arr = await ChamarArrayAsync("tecnicos_times"); }
        catch (ErroAdminException) { return times; }
        foreach (var t in arr)
            if (Guid.TryParse((string?)t["id"], out var id) && (string?)t["time_tecnico"] is { Length: > 0 } lado)
                times[id] = lado;
        return times;
    }

    /// <summary>Define o time do técnico (TimePelada.Vermelho / Amarelo); null tira o time.</summary>
    public Task DefinirTimeTecnicoAsync(Guid id, string? lado)
    {
        var p = new Dictionary<string, object> { ["p_atleta"] = id };
        if (!string.IsNullOrEmpty(lado)) p["p_time"] = lado;
        return ChamarAsync("definir_time_tecnico", p);
    }

    public Task DefinirAtletaAtivoAsync(Guid id, bool ativo) =>
        ChamarAsync("definir_atleta_ativo", new() { ["p_atleta"] = id, ["p_ativo"] = ativo });

    public async Task<List<ChegadaItem>> ObterChegadaAsync(Guid partidaId) =>
        (await ChamarArrayAsync("obter_chegada", new() { ["p_partida"] = partidaId }))
            .Select(t =>
            {
                var item = LerAtleta<ChegadaItem>(t);
                item.Lado = (string?)t["lado"] == TimePelada.Amarelo ? TimePelada.Amarelo : TimePelada.Vermelho;
                return item;
            }).ToList();

    public async Task<List<LinhaSumula>> ObterSumulaAsync(Guid partidaId) =>
        (await ChamarArrayAsync("obter_sumula", new() { ["p_partida"] = partidaId }))
            .Select(t => new LinhaSumula
            {
                AtletaId = Guid.Parse((string)t["atleta_id"]!),
                Nome = (string?)t["nome"] ?? "",
                Lado = (string?)t["lado"] ?? LinhaSumula.Casa,
                Numero = Inteiro(t["numero"]) ?? 1,
                Gols1T = Inteiro(t["gols_1t"]) ?? 0,
                Gols2T = Inteiro(t["gols_2t"]) ?? 0,
                GolsContra1T = Inteiro(t["gols_contra_1t"]) ?? 0,
                GolsContra2T = Inteiro(t["gols_contra_2t"]) ?? 0,
                Amarelo1T = Inteiro(t["amarelo_1t"]) ?? 0,
                Amarelo2T = Inteiro(t["amarelo_2t"]) ?? 0,
                Azul1T = Inteiro(t["azul_1t"]) ?? 0,
                Azul2T = Inteiro(t["azul_2t"]) ?? 0,
                Vermelho1T = Inteiro(t["vermelho_1t"]) ?? 0,
                Vermelho2T = Inteiro(t["vermelho_2t"]) ?? 0,
                Assistencias = Inteiro(t["assistencias"]) ?? 0,
                ChutesGol = Inteiro(t["chutes_gol"]) ?? 0,
                Defesas = Inteiro(t["defesas"]) ?? 0,
                PenaltisCometidos = Inteiro(t["penaltis_cometidos"]) ?? 0,
                PenaltisPerdidos = Inteiro(t["penaltis_perdidos"]) ?? 0,
                GolsAssistidos = LerGolsAssistidos(t["gols_assistidos"]),
                Assistencias1T = Inteiro(t["assistencias_1t"]) ?? 0,
                Assistencias2T = Inteiro(t["assistencias_2t"]) ?? 0,
                ChutesGol1T = Inteiro(t["chutes_gol_1t"]) ?? 0,
                ChutesGol2T = Inteiro(t["chutes_gol_2t"]) ?? 0,
                Defesas1T = Inteiro(t["defesas_1t"]) ?? 0,
                Defesas2T = Inteiro(t["defesas_2t"]) ?? 0,
                PenaltisCometidos1T = Inteiro(t["penaltis_cometidos_1t"]) ?? 0,
                PenaltisCometidos2T = Inteiro(t["penaltis_cometidos_2t"]) ?? 0,
                PenaltisPerdidos1T = Inteiro(t["penaltis_perdidos_1t"]) ?? 0,
                PenaltisPerdidos2T = Inteiro(t["penaltis_perdidos_2t"]) ?? 0,
                PassesCertos = Inteiro(t["passes_certos"]) ?? 0,
                PassesCertos1T = Inteiro(t["passes_certos_1t"]) ?? 0,
                PassesCertos2T = Inteiro(t["passes_certos_2t"]) ?? 0,
                FaltasCometidas = Inteiro(t["faltas_cometidas"]) ?? 0,
                FaltasCometidas1T = Inteiro(t["faltas_cometidas_1t"]) ?? 0,
                FaltasCometidas2T = Inteiro(t["faltas_cometidas_2t"]) ?? 0,
                Desarmes = Inteiro(t["desarmes"]) ?? 0,
                Desarmes1T = Inteiro(t["desarmes_1t"]) ?? 0,
                Desarmes2T = Inteiro(t["desarmes_2t"]) ?? 0,
                PassesErrados = Inteiro(t["passes_errados"]) ?? 0,
                PassesErrados1T = Inteiro(t["passes_errados_1t"]) ?? 0,
                PassesErrados2T = Inteiro(t["passes_errados_2t"]) ?? 0
            }).ToList();

    // ----- Partidas -----
    /// <summary>Cria a partida (Vermelho x Amarelo). dataHoraLocal é o horário digitado, no fuso do navegador.</summary>
    public async Task<Guid> CriarPartidaAsync(DateTime dataHoraLocal, int? rodada)
    {
        var fuso = await FusoAsync();
        var comFuso = new DateTimeOffset(DateTime.SpecifyKind(dataHoraLocal, DateTimeKind.Unspecified), fuso);
        var p = new Dictionary<string, object> { ["p_data_hora"] = comFuso.ToString("o", CultureInfo.InvariantCulture) };
        if (rodada is not null) p["p_numero_rodada"] = rodada.Value;

        var resp = await ChamarAsync("criar_partida", p);
        return Guid.Parse((string)resp!);
    }

    /// <summary>Depois de criar a partida: fecha as rodadas finalizadas, guarda cópia e limpa as escalações (nova_rodada_reset.sql). Não apaga pontos.</summary>
    public async Task<ResultadoNovaRodada> IniciarNovaRodadaAsync(Guid partidaNova)
    {
        var r = await ChamarAsync("iniciar_nova_rodada", new() { ["p_partida"] = partidaNova }) as JObject;
        var resetou = r?["resetou"] is { Type: JTokenType.Boolean } b && (bool)b;
        return new ResultadoNovaRodada(resetou, (string?)r?["mensagem"] ?? "");
    }

    public Task FinalizarPartidaAsync(Guid partidaId) => ChamarAsync("finalizar_partida", new() { ["p_partida"] = partidaId });
    public Task ReabrirPartidaAsync(Guid partidaId) => ChamarAsync("reabrir_partida", new() { ["p_partida"] = partidaId });

    // ----- Atletas -----
    /// <summary>Envia a foto (JPEG reduzido ou PNG) para o Storage e devolve a URL pública.</summary>
    public async Task<string> EnviarFotoAsync(byte[] foto)
    {
        try
        {
            var png = EhPng(foto);
            var caminho = $"{Guid.NewGuid():N}.{(png ? "png" : "jpg")}";
            var bucket = supabase.Storage.From(BucketFotos);
            await bucket.Upload(foto, caminho, new Supabase.Storage.FileOptions { ContentType = png ? "image/png" : "image/jpeg", Upsert = false });
            return bucket.GetPublicUrl(caminho);
        }
        catch (Exception ex)
        {
            throw new ErroAdminException("Não consegui enviar a foto: " + Traduzir(ex.Message));
        }
    }

    private static bool EhPng(byte[] b) => b.Length > 3 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;

    /// <summary>Registra o atleta. ativo = false deixa o atleta fora do mercado do Cartola (migração 35).</summary>
    public async Task<AtletaResumo> RegistrarAtletaAsync(string nome, IEnumerable<string> posicoes, string? fotoUrl, bool ativo = true)
    {
        var p = new Dictionary<string, object>
        {
            ["p_nome"] = nome,
            ["p_posicoes"] = posicoes.ToList()
        };
        if (!string.IsNullOrEmpty(fotoUrl)) p["p_foto_url"] = fotoUrl;

        var t = await ChamarAsync("registrar_atleta", p) as JObject
                ?? throw new ErroAdminException("Resposta inesperada ao registrar o atleta.");
        var novo = LerAtleta<AtletaResumo>(t);
        if (!ativo)
            await DefinirAtletaAtivoAsync(novo.Id, false);
        novo.Ativo = ativo;
        return novo;
    }

    /// <summary>Edita nome, posições e foto. fotoUrl nula mantém a foto atual, a menos que removerFoto seja true. ativo nulo não mexe no mercado.</summary>
    public async Task<AtletaResumo> EditarAtletaAsync(Guid id, string nome, IEnumerable<string> posicoes, string? fotoUrl, bool removerFoto, bool? ativo = null)
    {
        var p = new Dictionary<string, object>
        {
            ["p_atleta"] = id,
            ["p_nome"] = nome,
            ["p_posicoes"] = posicoes.ToList(),
            ["p_remover_foto"] = removerFoto
        };
        if (!string.IsNullOrEmpty(fotoUrl)) p["p_foto_url"] = fotoUrl;

        var t = await ChamarAsync("editar_atleta", p) as JObject
                ?? throw new ErroAdminException("Resposta inesperada ao editar o atleta.");
        var atleta = LerAtleta<AtletaResumo>(t);
        if (ativo is { } a)
        {
            await DefinirAtletaAtivoAsync(id, a);
            atleta.Ativo = a;
        }
        return atleta;
    }

    /// <summary>
    /// Grava as posições na ordem escolhida (a primeira é a principal). editar_atleta e registrar_atleta guardam em
    /// ordem alfabética; esta chamada (migração 0016) acerta a ordem depois. Devolve as posições como ficaram.
    /// </summary>
    public async Task<List<string>> OrdenarPosicoesAsync(Guid id, IEnumerable<string> posicoes)
    {
        try
        {
            var t = await ChamarAsync("ordenar_posicoes_atleta", new()
            {
                ["p_atleta"] = id,
                ["p_posicoes"] = posicoes.ToList()
            });
            return (t as JArray)?.Select(x => (string?)x ?? "").Where(x => x != "").ToList() ?? posicoes.ToList();
        }
        catch (ErroAdminException ex) when (ex.Message.Contains("ordenar_posicoes_atleta") || ex.Message.Contains("PGRST202"))
        {
            throw new ErroAdminException("O atleta foi salvo, mas a ordem das posições precisa da migração 0016 no Supabase.");
        }
    }

    // ----- Ordem de chegada e súmula -----
    /// <summary>Salva a ordem de chegada. O banco também coloca os atletas na súmula, no time escolhido.</summary>
    public Task SalvarChegadaAsync(Guid partidaId, IEnumerable<ChegadaItem> emOrdem) =>
        ChamarAsync("salvar_chegada", new()
        {
            ["p_partida"] = partidaId,
            ["p_itens"] = emOrdem.Select(i => new Dictionary<string, object>
            {
                ["atleta_id"] = i.Id.ToString(),
                ["lado"] = i.Lado
            }).ToList()
        });

    public Task SalvarSumulaAsync(Guid partidaId, IEnumerable<LinhaSumula> linhas, string? status)
    {
        var p = new Dictionary<string, object>
        {
            ["p_partida"] = partidaId,
            ["p_linhas"] = linhas.Select(l => new Dictionary<string, object>
            {
                ["atleta_id"] = l.AtletaId.ToString(),
                ["lado"] = l.Lado,
                ["numero"] = l.Numero,
                ["gols_1t"] = l.Gols1T,
                ["gols_2t"] = l.Gols2T,
                ["gols_contra_1t"] = l.GolsContra1T,
                ["gols_contra_2t"] = l.GolsContra2T,
                ["amarelo_1t"] = l.Amarelo1T,
                ["amarelo_2t"] = l.Amarelo2T,
                ["azul_1t"] = l.Azul1T,
                ["azul_2t"] = l.Azul2T,
                ["vermelho_1t"] = l.Vermelho1T,
                ["vermelho_2t"] = l.Vermelho2T,
                ["assistencias"] = l.Assistencias,
                ["chutes_gol"] = l.ChutesGol,
                ["defesas"] = l.Defesas,
                ["penaltis_cometidos"] = l.PenaltisCometidos,
                ["penaltis_perdidos"] = l.PenaltisPerdidos,
                ["gols_assistidos"] = l.GolsAssistidos
                    .Select(g => new Dictionary<string, object> { ["assistente"] = g.Assistente.ToString(), ["tempo"] = g.Tempo }).ToList(),
                ["assistencias_1t"] = l.Assistencias1T,
                ["assistencias_2t"] = l.Assistencias2T,
                ["chutes_gol_1t"] = l.ChutesGol1T,
                ["chutes_gol_2t"] = l.ChutesGol2T,
                ["defesas_1t"] = l.Defesas1T,
                ["defesas_2t"] = l.Defesas2T,
                ["penaltis_cometidos_1t"] = l.PenaltisCometidos1T,
                ["penaltis_cometidos_2t"] = l.PenaltisCometidos2T,
                ["penaltis_perdidos_1t"] = l.PenaltisPerdidos1T,
                ["penaltis_perdidos_2t"] = l.PenaltisPerdidos2T,
                ["passes_certos"] = l.PassesCertos,
                ["passes_certos_1t"] = l.PassesCertos1T,
                ["passes_certos_2t"] = l.PassesCertos2T,
                ["faltas_cometidas"] = l.FaltasCometidas,
                ["faltas_cometidas_1t"] = l.FaltasCometidas1T,
                ["faltas_cometidas_2t"] = l.FaltasCometidas2T,
                ["desarmes"] = l.Desarmes,
                ["desarmes_1t"] = l.Desarmes1T,
                ["desarmes_2t"] = l.Desarmes2T,
                ["passes_errados"] = l.PassesErrados,
                ["passes_errados_1t"] = l.PassesErrados1T,
                ["passes_errados_2t"] = l.PassesErrados2T
            }).ToList()
        };
        if (status is not null) p["p_status"] = status;
        return ChamarAsync("salvar_sumula", p);
    }

    // ----- Camisas por partida (tabela sumula_camisas; ver camisas_por_partida.sql) -----
    /// <summary>Camisas que o admin já salvou nesta partida. Atleta fora do dicionário = camisa ainda não definida.</summary>
    public async Task<Dictionary<Guid, (string Lado, int Numero)>> ObterCamisasAsync(Guid partidaId)
    {
        var salvas = new Dictionary<Guid, (string Lado, int Numero)>();
        foreach (var t in await ChamarArrayAsync("obter_camisas", new() { ["p_partida"] = partidaId }))
            salvas[Guid.Parse((string)t["atleta_id"]!)] = ((string?)t["lado"] ?? "", Inteiro(t["numero"]) ?? 0);
        return salvas;
    }

    /// <summary>Grava as camisas informadas e apaga as demais da partida (quem não vem na lista volta a "sem camisa").</summary>
    public Task SalvarCamisasAsync(Guid partidaId, IEnumerable<LinhaSumula> comCamisa) =>
        ChamarAsync("salvar_camisas", new()
        {
            ["p_partida"] = partidaId,
            ["p_itens"] = comCamisa.Select(l => new Dictionary<string, object>
            {
                ["atleta_id"] = l.AtletaId.ToString(),
                ["lado"] = l.Lado,
                ["numero"] = l.Numero
            }).ToList()
        });

    // ----- Vínculo conta ↔ atleta (migração 0002) -----
    public async Task<List<ContaUsuario>> ListarContasAsync() =>
        (await ChamarArrayAsync("admin_contas")).Select(t => new ContaUsuario
        {
            Id = Guid.Parse((string)t["id"]!),
            NomeUsuario = (string?)t["nome_usuario"] ?? "",
            NomeTime = (string?)t["nome_time"] ?? "",
            AtletaId = Guid.TryParse((string?)t["atleta_id"], out var a) ? a : null,
            AtletaNome = t["atleta_nome"]?.Type == JTokenType.Null ? null : (string?)t["atleta_nome"]
        }).ToList();

    /// <summary>Gera o código para a conta trocar a senha no login (migração 0007). Vale 24 horas, uma vez.</summary>
    public async Task<(string Codigo, DateTimeOffset ExpiraEm)> GerarCodigoSenhaAsync(Guid usuarioId)
    {
        var t = await ChamarAsync("admin_gerar_codigo_senha", new() { ["p_usuario"] = usuarioId }) as JObject
                ?? throw new ErroAdminException("Resposta inesperada ao gerar o código.");
        return ((string)t["codigo"]!, DateTimeOffset.Parse((string)t["expira_em"]!, System.Globalization.CultureInfo.InvariantCulture));
    }

    /// <summary>Liga a conta ao atleta. Conta nula desvincula.</summary>
    public Task VincularContaAsync(Guid atletaId, Guid? usuarioId) =>
        ChamarAsync("vincular_conta_atleta", new()
        {
            ["p_atleta"] = atletaId,
            ["p_usuario"] = usuarioId!   // null vira JSON null: desvincula
        });

    // ----- Lances um a um (migração 0004) -----
    /// <summary>Troca todos os lances da partida pelos da lista, na ordem dela.</summary>
    public Task SalvarLancesAsync(Guid partidaId, IEnumerable<LanceSalvo> lances) =>
        ChamarAsync("salvar_lances", new()
        {
            ["p_partida"] = partidaId,
            ["p_lances"] = lances.Select(l => new Dictionary<string, object?>
            {
                ["atleta_id"] = l.AtletaId.ToString(),
                ["lado"] = l.Lado,
                ["tipo"] = l.Tipo,
                ["tempo"] = l.Tempo,
                ["minuto"] = l.Minuto,
                ["assistente_id"] = l.AssistenteId?.ToString()
            }).ToList()
        });

    /// <summary>Os lances guardados da partida, na ordem do jogo (vazio se nunca foram salvos).</summary>
    public async Task<List<LanceSalvo>> ObterLancesAsync(Guid partidaId) =>
        (await ChamarArrayAsync("obter_lances", new() { ["p_partida"] = partidaId }))
            .Select(LerLance).ToList();

    internal static LanceSalvo LerLance(JToken t) => new(
        Guid.Parse((string)t["atleta_id"]!),
        (string?)t["nome"] ?? "",
        (string?)t["lado"] ?? LinhaSumula.Casa,
        (string?)t["tipo"] ?? "",
        Inteiro(t["tempo"]) ?? 0,
        Inteiro(t["minuto"]),
        Guid.TryParse((string?)t["assistente_id"], out var a) ? a : null,
        t["assistente_nome"]?.Type == JTokenType.Null ? null : (string?)t["assistente_nome"]);

    // ----- Cronômetro da súmula (migração 0005) -----
    public async Task<EstadoCronometro> ObterCronometroAsync(Guid partidaId) =>
        LerCronometro(await ChamarAsync("cronometro_da_partida", new() { ["p_partida"] = partidaId }));

    /// <summary>Começa o próximo tempo (1º, depois 2º) com a duração escolhida.</summary>
    public async Task<EstadoCronometro> IniciarPeriodoAsync(Guid partidaId, int duracaoSegundos) =>
        LerCronometro(await ChamarAsync("iniciar_periodo", new() { ["p_partida"] = partidaId, ["p_duracao_segundos"] = duracaoSegundos }));

    /// <summary>Pausar, continuar, +1 min, encerrar, reabrir ou apagar (constantes em <see cref="Cronometro"/>).</summary>
    public async Task<EstadoCronometro> MexerNoPeriodoAsync(Guid periodoId, string acao) =>
        LerCronometro(await ChamarAsync("mexer_no_periodo", new() { ["p_periodo"] = periodoId, ["p_acao"] = acao }));

    private static EstadoCronometro LerCronometro(JToken? t)
    {
        if (t is not JObject o) return EstadoCronometro.Vazio;
        var agora = Data(o["agora"]) ?? DateTimeOffset.UtcNow;
        var periodos = (o["periodos"] as JArray ?? new JArray()).Select(p => new PeriodoCronometro(
            Guid.Parse((string)p["id"]!),
            Inteiro(p["numero"]) ?? 1,
            Inteiro(p["duracao_segundos"]) ?? 60,
            Inteiro(p["acrescimo_segundos"]) ?? 0,
            Data(p["iniciado_em"]) ?? agora,
            Data(p["pausado_em"]),
            Inteiro(p["pausado_segundos"]) ?? 0,
            Data(p["encerrado_em"]))).ToList();
        return new EstadoCronometro(periodos, agora - DateTimeOffset.UtcNow);
    }

    private static DateTimeOffset? Data(JToken? t) =>
        t is null || t.Type == JTokenType.Null ? null
        : DateTimeOffset.TryParse((string?)t, System.Globalization.CultureInfo.InvariantCulture,
            System.Globalization.DateTimeStyles.AssumeUniversal, out var d) ? d : null;

    // ----- Infra -----
    private static T LerAtleta<T>(JToken t) where T : AtletaResumo, new() => new()
    {
        Id = Guid.Parse((string)t["id"]!),
        Nome = (string?)t["nome"] ?? "",
        FotoUrl = t["foto_url"]?.Type == JTokenType.Null ? null : (string?)t["foto_url"],
        Ativo = t["ativo"] is null || t["ativo"]!.Type == JTokenType.Null || (bool)t["ativo"]!,
        Posicoes = (t["posicoes"] as JArray ?? new JArray())
            .Select(x => PosicoesAtleta.Sigla((string?)x)).Where(s => s != "").Distinct().ToList()
    };

    private static int? Inteiro(JToken? t) => t is null || t.Type == JTokenType.Null ? null : (int?)t;

    private static DateTimeOffset? DataOuNulo(JToken? t, TimeSpan fuso)
    {
        var s = t is null || t.Type == JTokenType.Null ? null : (string?)t;
        return DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d)
            ? d.ToOffset(fuso) : null;
    }

    /// <summary>Fuso do navegador (o .NET no WebAssembly nem sempre conhece o fuso local).</summary>
    private async Task<TimeSpan> FusoAsync()
    {
        if (_fuso is not null) return _fuso.Value;
        try
        {
            var minutos = await js.InvokeAsync<double>("eval", "-new Date().getTimezoneOffset()");
            _fuso = TimeSpan.FromMinutes(minutos);
        }
        catch { _fuso = TimeSpan.Zero; }
        return _fuso.Value;
    }

    private async Task<JArray> ChamarArrayAsync(string funcao, Dictionary<string, object>? parametros = null) =>
        await ChamarAsync(funcao, parametros) as JArray ?? new JArray();

    private static List<GolAssistido> LerGolsAssistidos(JToken? token)
    {
        var lista = new List<GolAssistido>();
        if (token is not JArray arr) return lista;
        foreach (var e in arr)
            if (Guid.TryParse((string?)e["assistente"], out var id))
                lista.Add(new GolAssistido(id, (int?)e["tempo"] ?? 0));
        return lista;
    }

    private async Task<JToken?> ChamarAsync(string funcao, Dictionary<string, object>? parametros = null)
    {
        try
        {
            var resp = await supabase.Rpc(funcao, parametros ?? new Dictionary<string, object>());
            var conteudo = resp?.Content;
            if (string.IsNullOrWhiteSpace(conteudo)) return null;

            // Datas ficam como texto: a conversão para fuso é feita à mão
            using var leitor = new JsonTextReader(new StringReader(conteudo)) { DateParseHandling = DateParseHandling.None };
            return JToken.Load(leitor);
        }
        catch (Exception ex)
        {
            throw new ErroAdminException(Traduzir(ex.Message));
        }
    }

    /// <summary>O Postgrest devolve um JSON com "message"; extrai só o texto útil.</summary>
    private static string Traduzir(string bruto)
    {
        try
        {
            var msg = (string?)JObject.Parse(bruto)["message"];
            if (!string.IsNullOrWhiteSpace(msg))
            {
                if (msg.Contains("duplicate key", StringComparison.OrdinalIgnoreCase))
                    return "Há dois atletas com o mesmo número no mesmo lado.";
                return msg;
            }
        }
        catch { }
        return bruto;
    }
}