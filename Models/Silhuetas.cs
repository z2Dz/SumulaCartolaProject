namespace SumulaCartolaProject.Models;

/// <summary>
/// As silhuetas que o usuário (ou o admin) pode escolher no lugar da foto do atleta (vindas do Rivvals).
///
/// A escolha fica no próprio foto_url do atleta, com um endereço que identifica a silhueta e a cor:
/// "img/silhuetas/07.webp?cor=azul". Assim ela aparece em todas as telas que já mostram a foto, sem mudar
/// nenhuma consulta. As telas reconhecem pelo começo (<see cref="Prefixo"/>) e desenham a silhueta
/// (o arquivo é branco com fundo transparente: vira máscara, e a cor escolhida preenche).
///
/// Ordem: foto de verdade > silhueta escolhida > silhueta da posição (SilhuetasAtleta).
/// </summary>
public static class Silhuetas
{
    public const string Prefixo = "img/silhuetas/";
    public const int Total = 16;
    public const string CorPadrao = "menta";

    /// <summary>Uma cor da paleta: a da figura e a do círculo atrás.</summary>
    public sealed record Cor(string Chave, string Nome, string Figura, string Fundo);

    public static readonly IReadOnlyList<Cor> Paleta =
    [
        new("menta", "Menta", "#3ee0a1", "#0f3d2c"),
        new("verde", "Verde", "#4BE477", "#153D26"),
        new("azul", "Azul", "#70B8FF", "#182D49"),
        new("celeste", "Celeste", "#8FE3FF", "#0E3340"),
        new("vermelho", "Vermelho", "#FF626C", "#451D22"),
        new("laranja", "Laranja", "#FF9A3C", "#47260B"),
        new("amarelo", "Amarelo", "#F5C518", "#3A3008"),
        new("dourado", "Dourado", "#E8C26A", "#3B2E12"),
        new("roxo", "Roxo", "#B79CFF", "#2C1F4D"),
        new("rosa", "Rosa", "#FF8AC8", "#4A1832"),
        new("vinho", "Vinho", "#F08AA0", "#4A1424"),
        new("turquesa", "Turquesa", "#3EE0C8", "#0D3A35"),
        new("marinho", "Azul-marinho", "#7FA6FF", "#111C3D"),
        new("branco", "Branco", "#F2F5F3", "#2A3330"),
        new("preto", "Preto", "#0B0D0F", "#D9E2DD"),
    ];

    /// <summary>"img/silhuetas/07.webp?cor=azul".</summary>
    public static string Caminho(int numero, string? cor) =>
        $"{Prefixo}{numero:00}.webp?cor={(CorDe(cor) ?? Paleta[0]).Chave}";

    /// <summary>O endereço é de uma silhueta escolhida (e não de uma foto)?</summary>
    public static bool EhSilhueta(string? url) => Numero(url) is not null;

    /// <summary>"img/silhuetas/07.webp?cor=azul" → 7; null se não for silhueta.</summary>
    public static int? Numero(string? url)
    {
        if (url is null || !url.StartsWith(Prefixo, StringComparison.Ordinal)) return null;
        var nome = url[Prefixo.Length..].Split('.', '?')[0];
        return int.TryParse(nome, out var n) && n is >= 1 and <= Total ? n : null;
    }

    /// <summary>A cor que veio no endereço (ou a padrão).</summary>
    public static Cor CorDoEndereco(string? url)
    {
        var marca = url?.IndexOf("cor=", StringComparison.Ordinal) ?? -1;
        var chave = marca < 0 ? null : url![(marca + 4)..].Split('&')[0];
        return CorDe(chave) ?? Paleta[0];
    }

    public static Cor? CorDe(string? chave) => Paleta.FirstOrDefault(c => c.Chave == chave);

    /// <summary>O arquivo da silhueta (sem a cor), para o CSS.</summary>
    public static string Arquivo(int numero) => $"{Prefixo}{numero:00}.webp";
}
