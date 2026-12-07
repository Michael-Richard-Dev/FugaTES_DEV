using FugaTES.Aplicacao.Configuracao;

namespace R158.SapInboundReadiness.Tests;

/// <summary>
/// A ROTA DE RETORNO E DO AMBIENTE. Ela vai dentro do pre-cadastro dizendo ao Guardian onde
/// devolver a pesagem, entao a rota do outro ambiente grava no banco do outro ambiente.
///
/// Ate 07/11/2026 a tela de Ordens de Venda mandava uma constante fixa apontando para
/// https://webhook.site/&lt;uuid&gt;: toda pesagem de protocolo criado pelo desktop era devolvida num
/// servico publico de captura, nunca chegava a nossa rota, e a guarda de ambiente da devolutiva
/// nunca a via.
/// </summary>
public sealed class RotasRetornoSdTests
{
    private const string Host = "https://fugates.exemplo.com.br";

    [Theory]
    [InlineData("DEV110", "/venda")]
    [InlineData("QAS120", "/venda-qas120")]
    public void Cada_ambiente_tem_a_sua_rota(string ambiente, string caminho)
        => Assert.Equal(caminho, RotasRetornoSd.PorAmbiente(ambiente)!.Caminho);

    [Theory]
    [InlineData("DEV110", "/venda")]
    [InlineData("QAS120", "/venda-qas120")]
    public void A_rota_do_proprio_ambiente_e_aprovada(string ambiente, string caminho)
        => Assert.Null(RotasRetornoSd.Motivo(Host + caminho, ambiente));

    /// <summary>
    /// O CRUZAMENTO E O CASO QUE IMPORTA: o desktop do QAS mandando o Guardian devolver em /venda
    /// faria a pesagem do QAS entrar no banco do DEV, com credencial valida e sem erro nenhum.
    /// </summary>
    [Theory]
    [InlineData("QAS120", "/venda")]
    [InlineData("DEV110", "/venda-qas120")]
    public void Rota_do_outro_ambiente_e_recusada(string ambiente, string caminho)
        => Assert.Equal("SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE", RotasRetornoSd.Motivo(Host + caminho, ambiente));

    /// <summary>O caso real que estava no codigo: um servico publico de captura.</summary>
    [Fact]
    public void A_url_do_webhook_site_e_recusada()
        => Assert.Equal("SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE",
            RotasRetornoSd.Motivo("https://webhook.site/717543aa-e052-4a2d-95b1-53983c881c1e", "DEV110"));

    [Fact]
    public void Ausente_e_recusada()
        => Assert.Equal("SD_RETORNO_AUSENTE", RotasRetornoSd.Motivo(null, "DEV110"));

    /// <summary>
    /// http E ACEITO desde 07/11/2026 - e e a forma REAL da rota desta VM, que nao tem TLS.
    /// </summary>
    [Theory]
    [InlineData("http://192.168.17.40/venda", "DEV110")]
    [InlineData("http://192.168.17.40/venda-qas120", "QAS120")]
    public void Http_na_rota_do_ambiente_e_aceito(string url, string ambiente)
        => Assert.Null(RotasRetornoSd.Motivo(url, ambiente));

    /// <summary>
    /// http FORA DA REDE INTERNA E RECUSADO, e esta regra espelha a restricao do banco.
    ///
    /// Em 07/11/2026 o codigo passou a aceitar http e o banco continuou exigindo https: o motor do
    /// QAS120 reservava a linha, levava 23514 e devolvia "nada enviado" sem dizer o motivo. O teste
    /// existe para que as duas guardas nao voltem a divergir.
    /// </summary>
    [Theory]
    [InlineData("http://fugates.exemplo.com.br/venda")]
    [InlineData("http://webhook.site/venda")]
    // Host publico que SO SE PARECE com endereco privado: um prefixo textual o aceitaria.
    [InlineData("http://192.168.1.1.exemplo.com/venda")]
    public void Http_fora_da_rede_interna_e_recusado(string url)
        => Assert.Equal("SD_RETORNO_HTTP_EXTERNO", RotasRetornoSd.Motivo(url, "DEV110"));

    /// <summary>Toda a faixa privada, e o laco, valem - e nada mais.</summary>
    [Theory]
    [InlineData("http://192.168.17.40/venda", true)]
    [InlineData("http://10.30.3.2/venda", true)]
    [InlineData("http://172.16.0.1/venda", true)]
    [InlineData("http://172.31.255.254/venda", true)]
    [InlineData("http://127.0.0.1/venda", true)]
    [InlineData("http://172.15.0.1/venda", false)]
    [InlineData("http://172.32.0.1/venda", false)]
    [InlineData("http://11.0.0.1/venda", false)]
    [InlineData("http://192.169.0.1/venda", false)]
    [InlineData("http://exemplo.com.br/venda", false)]
    public void A_faixa_interna_e_exatamente_a_privada(string url, bool interna)
        => Assert.Equal(interna, RotasRetornoSd.EhHttpDaRedeInterna(new Uri(url)));

    /// <summary>https para fora segue valendo: o que a regra restringe e o texto claro.</summary>
    [Fact]
    public void Https_fora_da_rede_interna_continua_aceito()
        => Assert.Null(RotasRetornoSd.Motivo("https://fugates.exemplo.com.br/venda", "DEV110"));

    /// <summary>Esquema que nao e http nem https continua recusado.</summary>
    [Fact]
    public void Esquema_fora_de_http_e_https_e_recusado()
        => Assert.Equal("SD_RETORNO_ESQUEMA_INVALIDO", RotasRetornoSd.Motivo("ftp://192.168.17.40/venda", "DEV110"));

    [Theory]
    [InlineData("https://u:p@fugates.exemplo.com.br/venda", "SD_RETORNO_COM_CREDENCIAL")]
    [InlineData("https://fugates.exemplo.com.br/venda?x=1", "SD_RETORNO_COM_QUERY")]
    [InlineData("https://fugates.exemplo.com.br/venda#a", "SD_RETORNO_COM_QUERY")]
    [InlineData("/venda", "SD_RETORNO_NAO_ABSOLUTA")]
    public void O_que_nao_serve_de_rota_de_callback_e_recusado(string url, string esperado)
        => Assert.Equal(esperado, RotasRetornoSd.Motivo(url, "DEV110"));

    /// <summary>Caminho no nginx e sensivel a caixa: /Venda nao e /venda.</summary>
    [Fact]
    public void Caixa_diferente_no_caminho_e_recusada()
        => Assert.Equal("SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE", RotasRetornoSd.Motivo(Host + "/Venda", "DEV110"));

    /// <summary>Barra no fim e a mesma rota: o nginx a trata igual, e recusar seria ruido.</summary>
    [Fact]
    public void Barra_no_fim_nao_muda_a_rota()
        => Assert.Null(RotasRetornoSd.Motivo(Host + "/venda/", "DEV110"));

    /// <summary>
    /// O exemplo era "PRD" ate 07/12/2026, quando o ambiente de producao foi criado e passou a ter
    /// rota propria. Trocado por um nome que nao existe - e e para continuar nao existindo.
    /// </summary>
    [Theory]
    [InlineData("QAS140")]
    [InlineData("PRODUCAO")]
    public void Ambiente_fora_dos_aprovados_nao_tem_rota(string ambiente)
        => Assert.Equal("SD_RETORNO_AMBIENTE_NAO_APROVADO", RotasRetornoSd.Motivo(Host + "/venda", ambiente));

    /// <summary>Todo motivo tem explicacao propria: um codigo sem texto nao ajuda quem le a tela.</summary>
    [Fact]
    public void Todo_motivo_tem_explicacao()
    {
        string[] motivos =
        [
            "SD_RETORNO_AMBIENTE_NAO_APROVADO", "SD_RETORNO_AUSENTE", "SD_RETORNO_NAO_ABSOLUTA",
            "SD_RETORNO_ESQUEMA_INVALIDO", "SD_RETORNO_HTTP_EXTERNO", "SD_RETORNO_COM_CREDENCIAL",
            "SD_RETORNO_COM_QUERY", "SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE"
        ];

        foreach (var motivo in motivos)
            Assert.NotEqual(motivo, RotasRetornoSd.Explicar(motivo, "DEV110"));
    }
}
