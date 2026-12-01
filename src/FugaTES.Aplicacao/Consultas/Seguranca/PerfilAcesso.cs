namespace FugaTES.Aplicacao.Consultas.Seguranca;

/// <summary>As areas do painel que um perfil pode abrir.</summary>
/// <remarks>
/// E a lista do MENU, e nao das telas: o que o perfil governa e por onde se entra. Uma tela
/// alcancada por dentro de uma area permitida ja esta permitida - trancar por tela exigiria
/// repetir a decisao em cada uma, e e assim que uma fica de fora sem ninguem notar.
/// </remarks>
[Flags]
public enum AreaAcesso
{
    Nenhuma = 0,
    /// <summary>A tela de estado. TODO perfil a tem: sem ela o painel abre vazio.</summary>
    Inicio = 1,
    Configuracoes = 2,
    Cadastro = 4,
    ModuloAcm = 8,
    ModuloMm = 16,
    ModuloSd = 32,
    Seguranca = 64,
}

/// <summary>
/// Os quatro perfis do FugaTES, e o que cada um alcanca.
/// </summary>
/// <remarks>
/// <para>
/// FIXOS NO CODIGO, e nao editaveis por tela. O banco guarda apenas QUAL perfil cada usuario tem;
/// o que cada perfil PODE esta aqui. A razao e que a lista de areas e a do menu, e o menu vem do
/// codigo: se as duas vivessem em lugares diferentes, acrescentar uma entrada no painel deixaria
/// silenciosamente uma permissao sem dono - e ninguem descobriria ate alguem reclamar que nao ve
/// a tela nova.
/// </para>
/// <para>
/// Mudar o que um perfil alcanca e, portanto, mudar esta classe. E deliberado: e uma decisao de
/// quem conhece as telas, nao de quem administra usuarios, e fica registrada no historico do
/// repositorio em vez de numa linha de tabela que ninguem sabe quem mudou.
/// </para>
/// <para>
/// CONFIGURACOES E SEGURANCA SAO SO DO ADMIN. Sem isso, quem e de ACM abriria Seguranca e se
/// promoveria a Admin - a permissao protegeria tudo menos a si mesma.
/// </para>
/// </remarks>
public static class PerfisAcesso
{
    public const string Admin = "ADMIN";
    public const string Acm = "ACM";
    public const string Mm = "MM";
    public const string Sd = "SD";

    /// <summary>Os quatro, na ordem em que a tela os mostra.</summary>
    public static readonly string[] Todos = [Admin, Acm, Mm, Sd];

    /// <summary>O perfil padrao de quem ja existia quando a coluna nasceu.</summary>
    /// <remarks>
    /// ADMIN, e nao o mais restrito. Os usuarios que existiam antes da permissao viam tudo, e
    /// rebaixa-los numa migracao trancaria gente para fora do sistema sem aviso. Quem deve ser
    /// rebaixado, rebaixa-se pela tela, um a um, com alguem olhando.
    /// </remarks>
    public const string Padrao = Admin;

    private const AreaAcesso Comum = AreaAcesso.Inicio | AreaAcesso.Cadastro;

    /// <summary>O que o perfil alcanca. Perfil desconhecido nao alcanca NADA.</summary>
    /// <remarks>
    /// Desconhecido devolve <see cref="AreaAcesso.Nenhuma"/> em vez de um padrao generoso: um
    /// valor que nao esta na lista significa que alguem escreveu na coluna fora da tela, ou que o
    /// banco esta a frente do binario. Nos dois casos, abrir menos e o desfecho certo.
    /// </remarks>
    public static AreaAcesso Areas(string? perfil) => perfil switch
    {
        Admin => AreaAcesso.Inicio | AreaAcesso.Configuracoes | AreaAcesso.Cadastro
               | AreaAcesso.ModuloAcm | AreaAcesso.ModuloMm | AreaAcesso.ModuloSd
               | AreaAcesso.Seguranca,
        Acm => Comum | AreaAcesso.ModuloAcm,
        Mm => Comum | AreaAcesso.ModuloMm,
        Sd => Comum | AreaAcesso.ModuloSd,
        _ => AreaAcesso.Nenhuma,
    };

    public static bool Pode(string? perfil, AreaAcesso area) => (Areas(perfil) & area) == area;

    public static bool Conhecido(string? perfil) => Array.IndexOf(Todos, perfil) >= 0;

    /// <summary>Nome da area para a tela de perfis. Uma so lista, para as duas nao divergirem.</summary>
    public static string Nome(AreaAcesso area) => area switch
    {
        AreaAcesso.Inicio => "Início",
        AreaAcesso.Configuracoes => "Configurações",
        AreaAcesso.Cadastro => "Cadastro",
        AreaAcesso.ModuloAcm => "Módulo › ACM",
        AreaAcesso.ModuloMm => "Módulo › MM",
        AreaAcesso.ModuloSd => "Módulo › SD",
        AreaAcesso.Seguranca => "Segurança",
        _ => area.ToString(),
    };

    /// <summary>Todas as areas, na ordem do menu. E a fonte da tela de perfis.</summary>
    public static readonly AreaAcesso[] TodasAreas =
    [
        AreaAcesso.Inicio, AreaAcesso.Configuracoes, AreaAcesso.Cadastro,
        AreaAcesso.ModuloAcm, AreaAcesso.ModuloMm, AreaAcesso.ModuloSd,
        AreaAcesso.Seguranca,
    ];
}
