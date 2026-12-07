# Publica o desktop (FugaTES.exe) em C:\FugaTES_DEV110.
#
# POR QUE ESTE SCRIPT EXISTE, e nao um "copia os arquivos":
#
#   - a pasta instalada guarda CONFIGURACAO ao lado dos binarios - FugaTES.carrier.json,
#     FugaTES.sd.json, os do MM, as pastas profiles e runtimes. Sobrescrever a pasta inteira
#     apagaria o perfil do ambiente, que e o que diz a qual SAP este desktop fala. Aqui so
#     "*.dll", "*.exe" e "*.pdb" sao trocados; nenhum .json e tocado;
#
#   - o aplicativo segura os DLLs enquanto roda. Copiar por cima com ele aberto falha no meio e
#     deixa a pasta com metade dos arquivos novos - pior do que nao ter comecado;
#
#   - e, sobretudo, porque relatorio de sucesso nao e prova. Em 06/11/2026 um publicador da VM
#     disse "no ar" duas vezes seguidas tendo instalado o pacote ANTIGO. Aqui, no fim, os
#     marcadores sao procurados DENTRO dos DLLs que ficaram na pasta.
#
# Uso:  .\Publicar-Desktop.ps1                 publica
#       .\Publicar-Desktop.ps1 -Conferir       nao altera nada: so diz o que esta instalado
#       .\Publicar-Desktop.ps1 -Destino D:\... outra pasta

[CmdletBinding()]
param(
    [string]$Destino = 'C:\FugaTES_DEV110',
    [switch]$Conferir
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$raiz = (Resolve-Path '..\..').Path

# Os marcadores conferidos no fim. Sao NOMES DE CODIGO das correcoes de 06/11/2026: se um deles
# some do binario instalado, aquela correcao nao esta la, qualquer que tenha sido a mensagem.
$marcadores = @(
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'LacresPorTipo';             Porque = 'lacre de carga e de testemunha separados' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'JsonDoGuardian';            Porque = 'Enter cru na observacao aceito' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'TipoAusente';               Porque = 'pesagem sem pre-cadastro nao e recusa' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'PedacoDeRotuloMaior';       Porque = 'placa entra, e a transportadora nao vai no campo de placa' },
    @{ Arquivo = 'FugaTES.Integracao.SAP.dll'; Marca = 'SapODataLoteV2';            Porque = 'itens da remessa numa transacao so' },
    @{ Arquivo = 'FugaTES.Integracao.SAP.dll'; Marca = 'currently being processed'; Porque = 'a trava da remessa e reconhecida' },
    # A rota do lote, e NAO o nome da variavel que a guarda usa: nome de variavel LOCAL nao fica
    # no assembly, fica no PDB. Conferido empiricamente contra a publicacao - "loteRemessa" dava
    # ausente num binario que a tinha. Marcador que nao se encontra nunca reprova tudo, inclusive
    # o que esta certo.
    @{ Arquivo = 'FugaTES.dll';                Marca = '/sap/opu/odata/sap/API_OUTBOUND_DELIVERY_SRV;v=2/$batch'; Porque = 'a guarda de rota conhece o lote' },

    # 06/11/2026, noite. Estes nasceram de uma janela de QAS120 mostrando dados do DEV110: o
    # titulo dizia o ambiente certo e a tela de dentro lia o banco errado, que e pior do que nao
    # abrir. Sem marcador, a publicacao seguinte confirmaria as correcoes da MANHA e nada diria
    # sobre a que motivou esta.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'QAS120';                    Porque = 'o segundo ambiente existe para o desktop' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'fugates_qas_sd_app';        Porque = 'o par banco+papel do QAS e conhecido' },
    # 09/11/2026: o TERCEIRO ambiente. Sem estes dois marcadores a publicacao do desktop do
    # QAS130 dizia "Publicado" sobre um binario que nunca ouviu falar dele - o par (banco, papel)
    # seria recusado na abertura e o erro apareceria como problema de credencial, longe da causa.
    # Foi essa a primeira publicacao do QAS130: ela passou em vinte marcadores sem conferir o
    # unico que era novo.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'fugates_qas130_sd_app';     Porque = 'o par banco+papel do QAS130 e conhecido' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = '/venda-qas130';             Porque = 'a rota de retorno do QAS130 existe' },
    # 26/11/2026: o QUARTO ambiente. Mesma licao do QAS130, que esta escrita acima - a primeira
    # publicacao dele passou em vinte marcadores sem conferir o unico que era novo. Aqui ela pesa
    # mais: o QAS110 compartilha o CLIENT com o DEV110 e a origem com os outros dois QAS, entao um
    # desktop sem estas entradas nao recusa por nao conhecer o ambiente - ele tem chance de fechar
    # o par como o do VIZINHO. Ver AmbientesSap.Qas110.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'QAS110';                    Porque = 'o quarto ambiente existe para o desktop' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'fugates_qas110_sd_app';     Porque = 'o par banco+papel do QAS110 e conhecido' },
    # A rota do QAS110 e a forma LONGA, e nao /venda-qas110: e a que o operador combinou com o
    # Guardian, e a guarda compara byte a byte. Ver RotasRetornoSd.Qas110.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = '/api/guardian/set26/callback/venda-qas110'; Porque = 'a rota de retorno do QAS110 existe, na forma longa' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'IngressosPrivadosReceptor'; Porque = 'a porta do receptor vem de uma lista, e nao de tres copias' },
    # 07/12/2026: o QUINTO ambiente, e o primeiro de PRODUCAO. Mesma licao escrita duas vezes
    # acima - a primeira publicacao do QAS130 e a do QAS110 passaram em vinte marcadores sem
    # conferir o unico que era novo. Aqui errar custa mais: um desktop de producao que nao conhece
    # o PRD recusaria o par (banco, papel) na abertura, e o erro apareceria como problema de
    # credencial, longe da causa.
    #
    # "PRD" NAO ENTRA COMO MARCADOR, e vale dizer por que, porque o motivo nao e o obvio. Ele FOI
    # medido: contra o C:\FugaTES_QAS130\FugaTES.Aplicacao.dll de 02/12/2026, compilado antes de
    # este ambiente existir, "PRD" da AUSENTE - ou seja, hoje ele discriminaria. O que ele nao da
    # e garantia para a frente: tres letras casam dentro de qualquer palavra ou token futuro que
    # as contenha, e no dia em que casarem o marcador passa a aprovar binario que nunca ouviu
    # falar do PRD. Marcador que sempre casa reprova nada, o que e tao ruim como o que nunca casa
    # (ver a nota do "loteRemessa" e a do "ambiente nao identificado"). Os quatro abaixo sao
    # longos o bastante para so existirem se o ambiente existir, e os quatro foram conferidos
    # PRESENTES num binario deste branch e AUSENTES no de 02/12/2026 - as duas metades da prova.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'fugates_prd_sd_app';        Porque = 'o par banco+papel do PRD e conhecido' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = '/api/guardian/set26/callback/venda-prd'; Porque = 'a rota de retorno do PRD existe, na forma longa' },
    # A MAQUINA, que no PRD e outra - e foi o que forcou a tabela MaquinasAprovadas a existir.
    # Enquanto os quatro ambientes dividiam a vm-fugatesbio, "maquina aprovada" e "maquina deste
    # ambiente" eram a mesma pergunta; com duas maquinas elas se separam, e um desktop sem esta
    # tabela abriria tunel para o host errado.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'vmfugatesprodfbc';          Porque = 'a maquina de producao esta na tabela de maquinas' },
    # E A AUSENCIA DO PAR SAP, que e uma decisao e nao uma falta: enquanto o SAP produtivo nao for
    # liberado, o PRD fica em AguardandoPar. Um par provisorio seria um par APROVADO, e gravaria no
    # endereco errado com toda a confianca. Quando o par entrar, este marcador continua valendo -
    # a lista some, mas o nome do campo fica no assembly.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'AguardandoPar';             Porque = 'o PRD sabe que ainda nao tem par SAP, em vez de inventar um' },
    # SO ASCII NOS MARCADORES. A primeira versao deste usava "ambiente nao identificado" COM til,
    # e o PowerShell 5.1 leu este arquivo (UTF-8 sem BOM) como ANSI: o marcador virou outra
    # sequencia de bytes e deu AUSENTE num binario que tem a correcao. Marcador que nunca casa
    # reprova para sempre - e um "o desktop esta atrasado" permanente ensina a ignorar o aviso.
    @{ Arquivo = 'FugaTES.dll';                Marca = 'AmbienteDesktop';           Porque = 'o titulo sai do par do carrier.json, e nao de um literal' },
    @{ Arquivo = 'FugaTES.dll';                Marca = 'SD_AMBIENTE_DA_JANELA_NAO_IDENTIFICADO'; Porque = 'a tela do SD nao cai no DEV por omissao' },
    @{ Arquivo = 'FugaTES.dll';                Marca = 'SD_BANCO_INVALIDO';         Porque = 'a tela do SD recusa banco de outro ambiente' },

    # 07/11/2026. A tela de Ordens de Venda tinha a rota de retorno como CONSTANTE apontando para
    # o webhook.site, e esse valor vai dentro do pre-cadastro dizendo ao Guardian onde devolver a
    # pesagem: o protocolo 69 do QAS120 esta gravado assim. Agora a rota vem do perfil e e
    # conferida contra o ambiente, e o campo adicional 1006 leva o nome do ambiente na criacao.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'SD_RETORNO_ROTA_DE_OUTRO_AMBIENTE'; Porque = 'a rota de retorno e conferida contra o ambiente' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'GUARDIAN_CAMPO_AMBIENTE_NAO_APROVADO'; Porque = 'o campo 1006 leva o ambiente, e so nome aprovado' },

    # 08/11/2026. O ZVXB entrou na lista do fluxo por decisao do operador, e a tela le a MESMA
    # lista que o motor - entao sem publicar o desktop a ordem aparece para o motor e nao para
    # quem olha. Foi o que aconteceu com a ordem 19: criada, recusada, e invisivel na tela.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'ZVXB';                      Porque = 'o tipo ZVXB esta na lista do fluxo da balanca' },
    # A referencia do protocolo passava de 33 caracteres e o Guardian recusava. A tela cria
    # protocolo pelo mesmo mapeador, entao a correcao precisa estar aqui tambem.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'SD_REFERENCIA_LONGA';       Porque = 'a referencia cabe em 33 caracteres' },

    # 09/11/2026, o dia do ACM. A tela de contratos monta a previa do protocolo pelos MESMOS
    # mapeadores do motor, entao sem publicar o desktop ela mostraria a numeracao que o Guardian
    # recusou hoje - e quem olha a previa concluiria que o motor esta errado.
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'CamposAdicionaisAcm';       Porque = 'campos 1000 sentido, 1001 centro, 1003 zero, 1006 ambiente' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'ACM_REFERENCE_SENTIDO_INVALIDO'; Porque = 'a referencia e ACM-contrato-D/C, e o sentido nao se inventa' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll';      Marca = 'ACM-1106-D';                Porque = 'a homologacao do 1106 vale nas duas numeracoes' },
    # Este vive no assembly do Guardian, e nao no da Aplicacao: marcador procurado no arquivo
    # errado da AUSENTE num binario correto, e foi assim que uma guarda da VM quase recusou um
    # pacote bom hoje.
    @{ Arquivo = 'FugaTES.Integracao.Guardian.dll'; Marca = 'GuardianContractRejected'; Porque = 'a recusa do contrato no SOAP tem codigo e mensagem' },
    # A FRENTE DO LOGIN E DO PAINEL POR MODULOS, que estava solta desde 18/11/2026 e nunca teve
    # marcador nenhum aqui. Em 01/12/2026, ao publicar a tela no DEV110 e no QAS130, isso apareceu:
    # a publicacao levaria a tela e a verificacao final NAO a provaria - vinte e seis marcadores
    # OK e nada dizendo se o login chegou. E a mesma lacuna que o comentario do QAS110 descreve,
    # vinte linhas acima, por outro motivo.
    #
    # O ASSEMBLY E FugaTES.dll, e nao FugaTES.WinForms.dll: o projeto do desktop tem AssemblyName
    # "FugaTES", e o .exe ao lado e so o lancador. Procurar pelo nome do projeto nao acha nada, e
    # nao achar nada aqui se le como "desktop atrasado".
    #
    # OS TRES FORAM VALIDADOS contra C:\FugaTES_QAS110\FugaTES.dll, que sabidamente tem a tela,
    # ANTES de entrarem nesta lista - marcador que nunca casa e falha permanente, e "quem confere
    # tambem precisa ser conferido" vale para quem escreve o conferidor.
    @{ Arquivo = 'FugaTES.dll';                Marca = 'AutenticadorUsuarioBanco';      Porque = 'o login confere no banco do FugaTES, direto, e nao pela API de leitura' },
    @{ Arquivo = 'FugaTES.dll';                Marca = 'ConexaoUsuariosPostgreSql';     Porque = 'a conexao de usuarios existe, com papel proprio e escrita' },
    @{ Arquivo = 'FugaTES.dll';                Marca = 'AutenticadorIndisponivel';  Porque = 'estacao sem consulta DIZ isso, em vez de responder invalido a tudo' },
    @{ Arquivo = 'FugaTES.dll';                Marca = 'FrmModulos';                Porque = 'o painel abre por modulo, e nao por lista de botoes' }
)

# Procura nas DUAS codificacoes: nome de tipo e de membro ficam em UTF-8 no assembly, literal de
# string fica em UTF-16. Procurar so numa delas acha metade e mente sobre a outra.
#
# A BUSCA E POR BYTES, e nao por texto decodificado. Decodificar o arquivo inteiro como UTF-16 so
# acha o literal se ele comecar em offset PAR - e, no primeiro teste deste script, "currently
# being processed" dava ausente num binario que o tinha, so por alinhamento. Converter os bytes
# com ISO-8859-1 preserva cada byte como um caractere e torna a posicao irrelevante.
#
# E o segundo verificador furado do dia: antes, "strings" nao existia na maquina e devolvia vazio
# em silencio. Quem confere tambem precisa ser conferido.
$bytePorByte = [Text.Encoding]::GetEncoding(28591)   # ISO-8859-1: 1 byte = 1 caractere

function Tem-Marca([string]$caminho, [string]$marca) {
    if (-not (Test-Path -LiteralPath $caminho)) { return $false }
    $conteudo = $bytePorByte.GetString([IO.File]::ReadAllBytes($caminho))
    $emUtf8 = $bytePorByte.GetString([Text.Encoding]::UTF8.GetBytes($marca))
    if ($conteudo.Contains($emUtf8)) { return $true }
    $emUtf16 = $bytePorByte.GetString([Text.Encoding]::Unicode.GetBytes($marca))
    return $conteudo.Contains($emUtf16)
}

function Mostrar-Marcadores([string]$pasta) {
    $faltando = 0
    foreach ($m in $marcadores) {
        $caminho = Join-Path $pasta $m.Arquivo
        if (Tem-Marca $caminho $m.Marca) {
            Write-Host ("  OK      {0,-26} {1}" -f $m.Marca, $m.Porque)
        } else {
            Write-Host ("  AUSENTE {0,-26} {1}" -f $m.Marca, $m.Porque) -ForegroundColor Yellow
            $faltando++
        }
    }
    return $faltando
}

Write-Host "destino ... $Destino"
if (-not (Test-Path -LiteralPath $Destino)) { throw "Pasta de destino nao existe: $Destino" }

if ($Conferir) {
    Write-Host ''
    Write-Host 'O que esta instalado agora (nada foi alterado):'
    $faltando = Mostrar-Marcadores $Destino
    Write-Host ''
    if ($faltando -gt 0) { Write-Host "$faltando marcador(es) ausente(s): o desktop esta atrasado." }
    else { Write-Host 'Todos os marcadores presentes.' }
    exit 0
}

# ------------------------------------------------------------------ 1. o aplicativo esta aberto?

# Os dois: a tela e o coletor que ela inicia. Qualquer um dos dois segura os DLLs.
$abertos = @(Get-Process -Name 'FugaTES', 'FugaTES.HostIntegracao' -ErrorAction SilentlyContinue)
if ($abertos.Count -gt 0) {
    $nomes = ($abertos | ForEach-Object { "$($_.ProcessName) (PID $($_.Id))" }) -join ', '
    throw "Feche o aplicativo antes de publicar. Em execucao: $nomes. Nada foi alterado."
}

# ------------------------------------------------------------------------------- 2. gerar o novo

$staging = Join-Path ([IO.Path]::GetTempPath()) ("fugates-desktop-" + [Guid]::NewGuid().ToString('N'))
Write-Host ''
Write-Host 'compilando a publicacao...'
& dotnet publish (Join-Path $raiz 'src\FugaTES.WinForms\FugaTES.WinForms.csproj') -c Release -o $staging --nologo -v q
if ($LASTEXITCODE -ne 0) { throw "dotnet publish falhou com codigo $LASTEXITCODE. Nada foi alterado." }

# Antes de trocar: o que vai ser gerado tem de trazer as correcoes. Publicar um binario velho por
# cima de um velho seria uma operacao sem efeito com relatorio de sucesso - ja aconteceu hoje.
Write-Host ''
Write-Host 'conferindo o que foi compilado:'
if ((Mostrar-Marcadores $staging) -gt 0) {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    throw 'A publicacao compilada nao tem todos os marcadores. Nada foi alterado.'
}

# ----------------------------------------------------- 3. o conjunto de binarios tem de bater

$novos = Get-ChildItem -LiteralPath $staging -File | Where-Object { $_.Extension -in '.dll', '.exe', '.pdb' }
$atuais = Get-ChildItem -LiteralPath $Destino -File | Where-Object { $_.Extension -in '.dll', '.exe', '.pdb' }

# Binario que existe no novo e nao no instalado significa DEPENDENCIA NOVA - e aí o deps.json
# tambem precisaria mudar, o que este script nao faz de proposito. Parar e o certo.
$sobrando = Compare-Object $novos.Name $atuais.Name | Where-Object { $_.SideIndicator -eq '<=' }
if ($sobrando) {
    $lista = ($sobrando | ForEach-Object { $_.InputObject }) -join ', '
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    throw "A publicacao traz binario que nao existe na pasta instalada: $lista. Isso indica dependencia nova, e o deps.json tambem precisaria mudar. Nada foi alterado."
}

# -------------------------------------------------------------------- 4. copia de seguranca

$backup = "$Destino.bak-" + (Get-Date -Format 'yyyyMMdd_HHmmss')
Write-Host ''
Write-Host "copia de seguranca em $backup"
Copy-Item -LiteralPath $Destino -Destination $backup -Recurse -Force

# ----------------------------------------------------------------------------- 5. trocar

try {
    foreach ($arquivo in $novos) {
        Copy-Item -LiteralPath $arquivo.FullName -Destination (Join-Path $Destino $arquivo.Name) -Force
    }
    Write-Host "$($novos.Count) binario(s) trocado(s). Nenhum .json foi tocado."
}
catch {
    Write-Host 'FALHOU no meio da troca. Restaurando a copia de seguranca.' -ForegroundColor Red
    Copy-Item -LiteralPath (Join-Path $backup '*') -Destination $Destino -Recurse -Force
    throw
}
finally {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
}

# --------------------------------------------------------- 6. conferir o que FICOU na pasta

Write-Host ''
Write-Host 'conferindo o que ficou instalado:'
$faltando = Mostrar-Marcadores $Destino
if ($faltando -gt 0) {
    Write-Host 'Marcador ausente DEPOIS da troca. Restaurando a copia de seguranca.' -ForegroundColor Red
    Copy-Item -LiteralPath (Join-Path $backup '*') -Destination $Destino -Recurse -Force
    throw 'Publicacao revertida.'
}

Write-Host ''
Write-Host 'Publicado. Os marcadores foram conferidos DENTRO dos binarios instalados.'
Write-Host "Para voltar:  Copy-Item -LiteralPath '$backup\*' -Destination '$Destino' -Recurse -Force"
