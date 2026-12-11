using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace SumulaCartolaProject.Models;

/// <summary>Só o que a faixa da rodada no Início precisa da partida (a tabela partidas é aberta para quem está logado).</summary>
[Table("partidas")]
public class PartidaProxima : BaseModel
{
    [PrimaryKey("id")] public Guid Id { get; set; }
    [Column("numero_rodada")] public int NumeroRodada { get; set; }
    [Column("data_hora")] public DateTimeOffset DataHora { get; set; }
    [Column("status")] public string Status { get; set; } = "";
}
