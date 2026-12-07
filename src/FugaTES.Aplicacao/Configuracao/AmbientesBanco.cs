namespace FugaTES.Aplicacao.Configuracao;

/// <summary>
/// Um ambiente do PostgreSQL: o BANCO e os PAPEIS que valem nele. Os dois so valem JUNTOS.
/// </summary>
/// <param name="Nome">O mesmo nome do ambiente SAP correspondente - ver <see cref="AmbientesSap"/>.</param>
public sealed record AmbienteBanco(
    string Nome,
    string Banco,
    string PapelAcm,
    string PapelSd,
    string PapelLeitura,
    string PapelSapInbound,
    string PapelMm,
    string PapelDesktop,
    /// <summary>
    /// Papel do cadastro de usuarios do FugaTES: le e GRAVA em fugates.usuario.
    /// </summary>
    /// <remarks>
    /// PAPEL PROPRIO, e nao o de leitura nem o do desktop. O de leitura e GET-only por desenho
    /// e serve a API privada; o do desktop carrega as outras telas. Misturar faria revogar um
    /// revogar o outro - a mesma razao pela qual o fluxo SD ganhou o dele em 31/10/2026.
    ///
    /// A tabela e do FugaTES e so dela: usuario que entra no sistema. Nada aqui tem relacao com
    /// credencial de SAP, que vive no servidor e por outro caminho.
    /// </remarks>
    string PapelUsuario)
{
    /// <summary>Todos os papeis deste ambiente, para a conferencia do par.</summary>
    public string[] Papeis => [PapelAcm, PapelSd, PapelLeitura, PapelSapInbound, PapelMm, PapelDesktop, PapelUsuario];

    public bool TemPapel(string? papel)
        => papel is not null && Array.Exists(Papeis, p => string.Equals(p, papel, StringComparison.Ordinal));
}

/// <summary>
/// Os bancos com que o FugaTES pode falar, no cluster 18/fugatesacmdev da VM (porta 5433).
///
/// Ate 06/11/2026 existia um so, e "fugates_dev" estava escrito como literal em cerca de TRINTA
/// lugares do codigo de producao, quase todos em guardas que lancam. Isso nao era descuido: e o
/// que impede o sistema de gravar num banco que ninguem aprovou. Esta lista preserva essa
/// propriedade; o que muda e que agora ha dois nomes nela.
///
/// O PAR E INDIVISIVEL, pela mesma razao do par origem+sap-client em <see cref="AmbientesSap"/>:
/// o banco do QAS com o papel do DEV nao e ambiente nenhum. Aqui isso importa ainda mais, porque
/// os papeis sao do CLUSTER e nao do banco - sem conferir o par, uma cadeia de conexao com o nome
/// do banco trocado passaria pela guarda e so falharia no servidor, se falhasse.
///
/// QUEM ACEITA O QUE E DECISAO DE CADA FLUXO, e nao desta lista. Em 06/11/2026 so o caminho SD
/// foi convertido: o ACM e o MM continuam presos ao DEV110, e e por isso que as guardas recebem
/// os ambientes que aceitam em vez de consultarem <see cref="Aprovados"/> por conta propria.
/// Ampliar e acrescentar um ambiente na chamada, deliberadamente.
/// </summary>
public static class AmbientesBanco
{
    /// <summary>Desenvolvimento. O unico que existia ate 06/11/2026.</summary>
    public static readonly AmbienteBanco Dev110 = new(
        Nome: "DEV110",
        Banco: "fugates_dev",
        PapelAcm: "fugates_acm_hml_app",
        PapelSd: "fugates_sd_app",
        PapelLeitura: "fugates_dev_read_app",
        PapelSapInbound: "fugates_sap_inbound_app",
        PapelMm: "fugates_mm_app",
        PapelDesktop: "fugates_dev_app",
        PapelUsuario: "fugates_usuario_app");

    /// <summary>
    /// Qualidade. Banco proprio, PAPEIS proprios - e isso e deliberado: papel no PostgreSQL e do
    /// cluster, nao do banco. Reusar os papeis do DEV faria uma cadeia de conexao com o nome do
    /// banco trocado cruzar os ambientes em silencio; com papeis proprios, a credencial do QAS
    /// simplesmente nao abre o banco do DEV.
    /// </summary>
    public static readonly AmbienteBanco Qas120 = new(
        Nome: "QAS120",
        Banco: "fugates_qas",
        PapelAcm: "fugates_qas_acm_app",
        PapelSd: "fugates_qas_sd_app",
        PapelLeitura: "fugates_qas_read_app",
        PapelSapInbound: "fugates_qas_sap_inbound_app",
        PapelMm: "fugates_qas_mm_app",
        PapelDesktop: "fugates_qas_app",
        PapelUsuario: "fugates_qas_usuario_app");

    /// <summary>
    /// Qualidade 130. Banco e papeis PROPRIOS, e aqui isso deixou de ser so higiene.
    ///
    /// O QAS130 compartilha a ORIGEM do SAP com o QAS120 (ver AmbientesSap.Qas130): la so o
    /// client separa os dois. Se o client de um processo estiver trocado, o par SAP fecha como se
    /// fosse o outro ambiente - e o que impede o estrago e esta lista, porque a cadeia de conexao
    /// continua sendo a do banco/papel do ambiente certo e o par (banco, papel) NAO fecha. O
    /// processo recusa a partida em vez de gravar no SAP errado.
    ///
    /// Reusar "fugates_qas" aqui destruiria essa segunda defesa.
    ///
    /// O nome do banco nao segue o do QAS120 ("fugates_qas", sem numero) de proposito: o QAS120
    /// nasceu quando havia um so ambiente de qualidade, e renomea-lo hoje pararia servicos que
    /// estao no ar. A assimetria e conhecida, nao esquecimento.
    /// </summary>
    public static readonly AmbienteBanco Qas130 = new(
        Nome: "QAS130",
        Banco: "fugates_qas130",
        PapelAcm: "fugates_qas130_acm_app",
        PapelSd: "fugates_qas130_sd_app",
        PapelLeitura: "fugates_qas130_read_app",
        PapelSapInbound: "fugates_qas130_sap_inbound_app",
        PapelMm: "fugates_qas130_mm_app",
        PapelDesktop: "fugates_qas130_app",
        PapelUsuario: "fugates_qas130_usuario_app");

    /// <summary>
    /// Qualidade 110. Banco e papeis PROPRIOS, pela mesma razao do QAS130 - e aqui ha uma terceira.
    ///
    /// O QAS110 compartilha a ORIGEM do SAP com o QAS120 e o QAS130 (so o client separa os tres) e
    /// compartilha o CLIENT com o DEV110: "110" nos dois, em hosts que diferem por uma letra
    /// ("ds4ci" e "qs4ci"). Ver AmbientesSap.Qas110.
    ///
    /// Entao, para este ambiente, NENHUM dos dois campos do par SAP separa sozinho: contra os QAS
    /// a origem e igual, contra o DEV110 o client e igual. O par SAP continua fechando certo
    /// porque e conferido INTEIRO - mas a margem caiu, e o que sobra de segunda defesa e esta
    /// lista: um processo do QAS110 com o client ou a origem trocados ainda carrega a cadeia de
    /// conexao do QAS110, e o par (banco, papel) nao fecha com o do vizinho.
    ///
    /// Reusar "fugates_qas_*" ou "fugates_qas130_*" aqui destruiria essa defesa justamente no
    /// ambiente onde ela e mais necessaria.
    /// </summary>
    public static readonly AmbienteBanco Qas110 = new(
        Nome: "QAS110",
        Banco: "fugates_qas110",
        PapelAcm: "fugates_qas110_acm_app",
        PapelSd: "fugates_qas110_sd_app",
        PapelLeitura: "fugates_qas110_read_app",
        PapelSapInbound: "fugates_qas110_sap_inbound_app",
        PapelMm: "fugates_qas110_mm_app",
        PapelDesktop: "fugates_qas110_app",
        PapelUsuario: "fugates_qas110_usuario_app");

    /// <summary>
    /// Producao, criada em 07/12/2026 em MAQUINA PROPRIA - vmfugatesprodfbc, 192.168.17.237 (ver
    /// <see cref="MaquinasAprovadas"/>). Primeiro ambiente que nao divide VM com os outros.
    ///
    /// ELE ENTRA AQUI ANTES DE TER PAR SAP, e isso e deliberado. O par produtivo (origem e client)
    /// ainda nao foi publicado pelo time do SAP, entao <see cref="AmbientesSap"/> NAO tem linha de
    /// PRD - ver <see cref="AmbientesSap.AguardandoPar"/>. O efeito e o desejado: banco, papeis,
    /// portas, unidades e maquina ja existem e podem ser instalados e conferidos, e qualquer
    /// caminho que fale com o SAP recusa este ambiente, porque o par dele nao e aprovado. Um
    /// ambiente de producao que ainda nao alcanca o SAP e exatamente o que se quer enquanto o
    /// endereco nao esta confirmado.
    ///
    /// O NOME NAO CODIFICA O CLIENT, ao contrario dos outros quatro. Nao e descuido: o client
    /// vive no par SAP, que e justamente o que falta, e renomear depois custaria o banco, os sete
    /// papeis, as unidades, as rotas do nginx e o campo 1006 do Guardian. Decidido com o operador
    /// em 07/12/2026.
    /// </summary>
    public static readonly AmbienteBanco Prd = new(
        Nome: "PRD",
        Banco: "fugates_prd",
        PapelAcm: "fugates_prd_acm_app",
        PapelSd: "fugates_prd_sd_app",
        PapelLeitura: "fugates_prd_read_app",
        PapelSapInbound: "fugates_prd_sap_inbound_app",
        PapelMm: "fugates_prd_mm_app",
        PapelDesktop: "fugates_prd_app",
        PapelUsuario: "fugates_prd_usuario_app");

    public static readonly AmbienteBanco[] Aprovados = [Dev110, Qas120, Qas130, Qas110, Prd];

    /// <summary>
    /// O ambiente deste par, entre os que o chamador ACEITA - e nulo quando o par nao e de nenhum
    /// deles, inclusive quando banco e papel existem mas pertencem a ambientes diferentes.
    ///
    /// Os ambientes aceitos vem do chamador de proposito: converter uma guarda compartilhada para
    /// consultar a lista inteira ampliaria, de uma vez, fluxos que ninguem pediu para ampliar.
    /// </summary>
    public static AmbienteBanco? Por(string? banco, string? papel, params AmbienteBanco[] aceitos)
    {
        var b = banco?.Trim();
        var p = papel?.Trim();
        if (string.IsNullOrEmpty(b) || string.IsNullOrEmpty(p)) return null;
        var lista = aceitos is { Length: > 0 } ? aceitos : Aprovados;
        return Array.Find(lista, a => string.Equals(a.Banco, b, StringComparison.Ordinal) && a.TemPapel(p));
    }

    public static bool EhPar(string? banco, string? papel, params AmbienteBanco[] aceitos)
        => Por(banco, papel, aceitos) is not null;

    /// <summary>O ambiente de um banco, sem olhar papel. So para mensagem e diagnostico.</summary>
    public static AmbienteBanco? PorBanco(string? banco)
        => banco is null ? null : Array.Find(Aprovados, a => string.Equals(a.Banco, banco.Trim(), StringComparison.Ordinal));

    /// <summary>
    /// O ambiente de banco que corresponde a um ambiente SAP, pelo NOME.
    ///
    /// Existe para uma invariante que vale mais do que qualquer lista: O AMBIENTE DE UM PROCESSO
    /// E UM SO. Um motor configurado para o SAP QAS120 tem de gravar no banco do QAS120 - gravar
    /// no do DEV seria o cruzamento mais caro possivel, porque a pesagem entraria num ambiente e
    /// a remessa no outro, as duas com credencial valida e sem erro nenhum.
    ///
    /// Por isso o motor nao "aceita os dois": ele deriva daqui o UNICO banco que lhe serve.
    /// </summary>
    public static AmbienteBanco? PorNome(string? nome)
        => nome is null ? null : Array.Find(Aprovados, a => string.Equals(a.Nome, nome.Trim(), StringComparison.OrdinalIgnoreCase));
}
