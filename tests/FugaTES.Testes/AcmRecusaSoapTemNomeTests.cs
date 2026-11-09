using System.Net;
using System.Text;
using FugaTES.Aplicacao.Modelos.Guardian;
using FugaTES.Integracao.Guardian;

namespace FugaTES.Testes;

/// <summary>
/// A RECUSA DO CONTRATO NO SOAP TEM DE TER NOME.
///
/// Em 09/11/2026 os contratos 7 e 8 do QAS120 pararam em FALHA_DEFINITIVA com
/// R165U_SOAP_BUSINESS_REJECTED gravado e NADA que dissesse por que: o cliente lancava apenas o
/// codigo do &lt;Erro&gt; e o pipeline o descartava. Foi o sexto ponto cego da mesma familia na
/// semana - o estado nomeia o tipo de falha e nao a causa.
///
/// O que passou a sair, e por que cada parte e segura:
///   - o codigo do &lt;Erro&gt;: inteiro, nao e credencial por construcao;
///   - os NOMES dos elementos da resposta: esquema, nao dado. O envelope de recusa deste servico
///     nao e conhecido, e os nomes dizem onde a mensagem mora - a proxima leitura vai dirigida ao
///     campo certo em vez de adivinhada;
///   - a mensagem, SO de elemento com nome numa lista curta e fechada, em forma segura.
/// Valor de elemento com nome desconhecido nao e lido: nome conhecido nao prova valor seguro.
/// </summary>
public sealed class AcmRecusaSoapTemNomeTests
{
    private const string Ns = "http://toledobrasil.com.br/WS_Guardian";
    private static readonly ContratoGuardianSet26 Venda = new("0000000007", "ACM contrato venda a terceiros",
        150000.000m, "308102", 0m, "309838") { CodigoEmissor = "20000104", CodigoItem = "7000002" };

    private static GuardianHttpOptions Options() => new()
    {
        ContratoSoapEndpoint = new Uri("https://guardian.invalid/WS_GUARDIAN_PLUS.asmx"),
        Timeout = TimeSpan.FromSeconds(10)
    };

    private static string Resposta(string inner)
        => $"<soap:Envelope xmlns:soap='http://schemas.xmlsoap.org/soap/envelope/'><soap:Body>" +
           $"<CadastraContratoResponse xmlns='{Ns}'>{inner}</CadastraContratoResponse></soap:Body></soap:Envelope>";

    private static async Task<GuardianHttpException> Recusa(string inner)
    {
        var client = new GuardianContratoSoapClient(new HttpClient(new Handler(Resposta(inner))), Options());
        return await Assert.ThrowsAsync<GuardianHttpException>(
            () => client.CadastrarComRespostaAsync(Venda, CancellationToken.None));
    }

    /// <summary>
    /// O codigo chega inteiro a quem decide o estado. Sem isso o banco guarda "recusado" e ninguem
    /// sabe sobre o que.
    /// </summary>
    [Theory]
    [InlineData("1")]
    [InlineData("27")]
    [InlineData("-4")]
    public async Task O_codigo_da_recusa_chega_a_excecao(string codigo)
    {
        var erro = await Recusa($"<Erro>{codigo}</Erro>");

        Assert.Equal(int.Parse(codigo), erro.BusinessErrorCode);
    }

    /// <summary>
    /// Os nomes dos elementos vem junto: e o que diz onde a mensagem mora, sem adivinhacao.
    /// </summary>
    [Fact]
    public async Task Os_nomes_dos_elementos_da_resposta_vem_na_excecao()
    {
        var erro = await Recusa("<Erro>27</Erro><Contrato><Codigo>7</Codigo></Contrato><CampoNovo>x</CampoNovo>");

        Assert.Equal("CampoNovo,Codigo,Contrato,Erro", erro.ResponseElements);
        // O valor do elemento desconhecido NAO foi lido.
        Assert.Null(erro.BusinessMessage);
        Assert.DoesNotContain("x", erro.ResponseElements!.Split(',').Where(n => n == "x"));
    }

    /// <summary>
    /// Mensagem de elemento com nome na lista, em forma segura.
    /// </summary>
    [Theory]
    [InlineData("Mensagem", "Contrato ja existe para o parceiro")]
    [InlineData("Message", "Contract already exists")]
    [InlineData("Descricao", "Tipo de lancamento invalido")]
    [InlineData("Motivo", "Emissor nao cadastrado")]
    public async Task Mensagem_de_elemento_conhecido_e_lida(string elemento, string texto)
    {
        var erro = await Recusa($"<Erro>27</Erro><{elemento}>{texto}</{elemento}>");

        Assert.Equal(texto, erro.BusinessMessage);
    }

    /// <summary>
    /// A forma e normalizada antes de sair: controle vira espaco, espaco repetido colapsa, e o
    /// corte e em 256 - um log nao e lugar de despejar texto remoto inteiro.
    /// </summary>
    [Fact]
    public async Task Mensagem_sai_sem_controle_e_cortada()
    {
        var erro = await Recusa("<Erro>27</Erro><Mensagem>  linha&#9;um    e&#10;dois  </Mensagem>");

        Assert.Equal("linha um e dois", erro.BusinessMessage);

        var longa = await Recusa("<Erro>27</Erro><Mensagem>" + new string('x', 400) + "</Mensagem>");

        Assert.Equal(256, longa.BusinessMessage!.Length);
    }

    /// <summary>
    /// Elemento vazio volta NULO, nao "". A diferenca entre "o servico nao disse nada" e "nao
    /// existe campo" importa quando esta e a unica pista.
    /// </summary>
    [Theory]
    [InlineData("<Mensagem></Mensagem>")]
    [InlineData("<Mensagem>   </Mensagem>")]
    [InlineData("")]
    public async Task Mensagem_ausente_ou_vazia_volta_nula(string inner)
    {
        var erro = await Recusa("<Erro>27</Erro>" + inner);

        Assert.Null(erro.BusinessMessage);
    }

    /// <summary>
    /// Erro 0 nao e recusa: o caminho de sucesso nao pode ter virado excecao.
    /// </summary>
    [Fact]
    public async Task Erro_zero_continua_passando()
    {
        var client = new GuardianContratoSoapClient(new HttpClient(new Handler(
            Resposta("<Erro>0</Erro><Contrato><Codigo>0000000007</Codigo><Sequencial>9</Sequencial></Contrato>"))), Options());

        var resposta = await client.CadastrarComRespostaAsync(Venda, CancellationToken.None);

        Assert.Equal("0000000007", resposta.CodigoContratoConfirmado);
        Assert.Equal(9, resposta.SequencialContrato);
    }

    private sealed class Handler(string body) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken ct)
            => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            { Content = new StringContent(body, Encoding.UTF8, "text/xml") });
    }
}
