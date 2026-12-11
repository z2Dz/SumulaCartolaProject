namespace SumulaCartolaProject.Models;

/// <summary>Um tempo do jogo no cronômetro (tabela sumula_periodos, migração 0005).</summary>
public record PeriodoCronometro(
    Guid Id,
    int Numero,
    int DuracaoSegundos,
    int AcrescimoSegundos,
    DateTimeOffset IniciadoEm,
    DateTimeOffset? PausadoEm,
    int PausadoSegundos,
    DateTimeOffset? EncerradoEm);

/// <summary>O cronômetro da partida como veio do banco, com a diferença entre o relógio do servidor e o do celular.</summary>
public record EstadoCronometro(List<PeriodoCronometro> Periodos, TimeSpan DiferencaDoRelogio)
{
    public static readonly EstadoCronometro Vazio = new(new(), TimeSpan.Zero);

    /// <summary>A hora do servidor (o relógio do celular pode estar errado).</summary>
    public DateTimeOffset Agora => DateTimeOffset.UtcNow + DiferencaDoRelogio;

    public PeriodoCronometro? Aberto => Periodos.FirstOrDefault(p => p.EncerradoEm is null);
    public PeriodoCronometro? Ultimo => Periodos.LastOrDefault();
    public int ProximoNumero => (Ultimo?.Numero ?? 0) + 1;
}

/// <summary>
/// As contas do cronômetro (vindas do Rivvals). O banco guarda a HORA em que o tempo começou, quando pausou e
/// quanto ficou pausado; o tempo que passou é sempre calculado de novo. Por isso continua certo com o celular
/// bloqueado ou o app fechado.
///   passou = (fim, ou pausa, ou agora) - início - tempo pausado
///   falta  = duração + acréscimo - passou (nunca menos que zero)
/// </summary>
public static class Cronometro
{
    public const int MinutoMaximo = 200;

    public static int Total(PeriodoCronometro p) => p.DuracaoSegundos + p.AcrescimoSegundos;

    public static double Decorrido(PeriodoCronometro p, DateTimeOffset agora)
    {
        var ate = p.EncerradoEm ?? p.PausadoEm ?? agora;
        return Math.Max(0, (ate - p.IniciadoEm).TotalSeconds - p.PausadoSegundos);
    }

    public static double Restante(PeriodoCronometro p, DateTimeOffset agora) => Math.Max(0, Total(p) - Decorrido(p, agora));

    public static bool Esgotado(PeriodoCronometro p, DateTimeOffset agora) => Decorrido(p, agora) >= Total(p);

    public static bool Aberto(PeriodoCronometro p) => p.EncerradoEm is null;

    public static bool Pausado(PeriodoCronometro p) => p.EncerradoEm is null && p.PausadoEm is not null;

    /// <summary>O tempo jogado ("7:12"). Encerrado depois do fim do tempo conta só até o fim.</summary>
    public static double Jogado(PeriodoCronometro p, DateTimeOffset agora) => Math.Min(Decorrido(p, agora), Total(p));

    /// <summary>O minuto do lance de agora, como no futebol: de 0:00 a 0:59 é o 1', de 1:00 a 1:59 é o 2'...</summary>
    public static int MinutoDoLance(PeriodoCronometro p, DateTimeOffset agora) =>
        Math.Min(MinutoMaximo, (int)(Decorrido(p, agora) / 60) + 1);

    /// <summary>"09:58", "00:07", "1:05:00".</summary>
    public static string Formatar(double segundos)
    {
        var total = (int)Math.Ceiling(Math.Max(0, segundos) - 0.0001);   // "00:01" até o último segundo
        var horas = total / 3600;
        var minutos = total % 3600 / 60;
        var resto = total % 60;
        return horas > 0 ? $"{horas}:{minutos:00}:{resto:00}" : $"{minutos:00}:{resto:00}";
    }

    /// <summary>"7:12", "10:00".</summary>
    public static string FormatarCurto(double segundos)
    {
        var total = (int)Math.Round(Math.Max(0, segundos));
        return $"{total / 60}:{total % 60:00}";
    }

    // As ações de mexer_no_periodo
    public const string Pausar = "pausar", Continuar = "continuar", MaisUmMinuto = "mais_um_minuto",
        Encerrar = "encerrar", Reabrir = "reabrir", Apagar = "apagar";
}
