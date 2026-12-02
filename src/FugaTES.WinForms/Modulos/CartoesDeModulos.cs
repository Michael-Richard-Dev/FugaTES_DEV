using FugaTES.Aplicacao.Consultas.Seguranca;
using FugaTES.WinForms.Controles;

namespace FugaTES.WinForms.Modulos;

/// <summary>Os cartoes do menu Modulo: ACM, MM e SD.</summary>
/// <remarks>
/// <para>
/// So a LISTA mora aqui; o desenho e a montagem sao de <see cref="TelaDeCartoes{T}"/>, que o menu
/// de Cadastros usa igual. Ate 02/12/2026 esta classe era a tela inteira - quando o Cadastro
/// pediu o mesmo molde, manter duas copias do cartao faria as duas divergirem na primeira
/// correcao de layout.
/// </para>
/// <para>
/// OS ICONES SAO DA FONTE DO PROPRIO WINDOWS (Segoe MDL2 Assets), como os do menu lateral: nao
/// trazem arquivo novo para distribuir. Ficam ESCAPADOS e com nome porque o caractere cru e da
/// area de uso privado do Unicode - no editor e no diff ele aparece como um quadrado, e um dia
/// alguem o "corrigiria". O desenho de cada um foi conferido numa tira renderizada antes de
/// escolher: documento para o ACM, sacola para o MM, setas de ida e volta para o SD.
/// </para>
/// </remarks>
internal static class CartoesDeModulos
{
    private const char IconeAcm = '\uE7C3';
    private const char IconeMm = '\uE719';
    private const char IconeSd = '\uE8AB';

    /// <param name="areas">O que o perfil de quem entrou alcanca; o resto nem e criado.</param>
    /// <param name="disponivel">Se o modulo abre AGORA - falso em sessao de demonstracao.</param>
    internal static TelaDeCartoes<ModuloFugaTes> Criar(AreaAcesso areas, Func<ModuloFugaTes, bool> disponivel)
    {
        var cartoes = new List<CartaoDoMenu<ModuloFugaTes>>();

        // A ORDEM E A DO MENU ANTIGO: ACM, MM, SD. Quem ja usava a tela procura o cartao no lugar
        // onde o botao estava.
        if ((areas & AreaAcesso.ModuloAcm) != 0)
            cartoes.Add(new(ModuloFugaTes.Acm, "ACM", "Contratos e protocolos do ACM.",
                IconeAcm, IdentidadeVisualFugaTes.Verde, Keys.F1, disponivel(ModuloFugaTes.Acm)));

        if ((areas & AreaAcesso.ModuloMm) != 0)
            cartoes.Add(new(ModuloFugaTes.Mm, "MM", "Pedidos de compra lidos do SAP.",
                IconeMm, IdentidadeVisualFugaTes.Ambar, Keys.F2, disponivel(ModuloFugaTes.Mm)));

        if ((areas & AreaAcesso.ModuloSd) != 0)
            cartoes.Add(new(ModuloFugaTes.Sd, "SD", "Ordens de venda e devolutivas.",
                IconeSd, IdentidadeVisualFugaTes.VerdeEscuro, Keys.F3, disponivel(ModuloFugaTes.Sd)));

        return new TelaDeCartoes<ModuloFugaTes>("Módulos do FugaTES", cartoes);
    }
}
