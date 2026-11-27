# Envia para a VM os scripts de banco do QAS. So copia: nada e criado daqui.
#
#   inventariar-cluster.sh   - so LE catalogo do PostgreSQL, nunca altera
#   inventariar-servicos.sh  - so LE systemd, nginx e portas, nunca altera
#   criar-banco-qas.sh       - "conferir" e "ensaio" nao alteram nada; "aplicar" cria o QAS120
#   criar-banco-qas130.sh    - idem, para o QAS130; le o fugates_qas e nao altera ele
#   criar-banco-qas110.sh    - idem, para o QAS110; le o fugates_qas130 e nao altera ele
#   limpar-nginx.sh          - "conferir" nao altera nada; "aplicar" tira as copias .bak
#   conferir-guarda-motor.sh - so LE; diz se a guarda nova aceitaria o motor como esta hoje
#
# Uso:  .\Enviar-Banco.ps1

[CmdletBinding()]
param(
    [string]$Destino = 'michael@192.168.17.40',
    # A chave vai explicita, pela mesma razao do Enviar-Servicos.ps1: nao ha ~/.ssh/config nem
    # chave id_* nesta maquina, e sem -i o scp nao tem chave para oferecer - falha com
    # "Permission denied (publickey,password)", que se le como credencial recusada em vez de
    # credencial ausente.
    [string]$IdentityFile = 'C:\ProgramData\FugaTES\agentic\ssh\fugates-agentic-nt-ti-256',
    [string]$KnownHosts = 'C:\Users\TI\.ssh\known_hosts'
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

Write-Host 'enviando os scripts de banco do QAS'
foreach ($arquivo in @($IdentityFile, $KnownHosts)) {
    if (-not (Test-Path -LiteralPath $arquivo)) { throw "Pre-requisito SSH ausente: $arquivo" }
}
scp -i $IdentityFile -o "UserKnownHostsFile=$KnownHosts" `
    inventariar-cluster.sh criar-banco-qas.sh criar-banco-qas130.sh criar-banco-qas110.sh inventariar-servicos.sh limpar-nginx.sh conferir-guarda-motor.sh "${Destino}:~/"
if ($LASTEXITCODE -ne 0) { throw "scp falhou com codigo $LASTEXITCODE." }

Write-Host ''
Write-Host 'Na VM - o QAS120 (ja aplicado em 06/11/2026; aqui so para conferir):'
Write-Host '  chmod +x ~/inventariar-cluster.sh ~/criar-banco-qas.sh'
Write-Host '  sudo ~/criar-banco-qas.sh conferir   # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas.sh validar    # nao altera nada'
Write-Host ''
Write-Host 'Na VM - o QAS130. A origem e o fugates_qas, que e so LIDO:'
Write-Host '  chmod +x ~/criar-banco-qas130.sh'
Write-Host '  sudo ~/criar-banco-qas130.sh conferir   # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas130.sh ensaio     # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas130.sh aplicar'
Write-Host ''
Write-Host '  Depois do aplicar os seis papeis nascem SEM senha e nao autenticam ainda.'
Write-Host '  O proprio aplicar imprime a lista de \password para voce definir uma a uma,'
Write-Host '  e o "validar" so passa quando todas estiverem definidas.'
Write-Host ''
Write-Host ''
Write-Host 'Na VM - o QAS110. A origem e o fugates_qas130, que e so LIDO:'
Write-Host '  chmod +x ~/criar-banco-qas110.sh'
Write-Host '  sudo ~/criar-banco-qas110.sh conferir   # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas110.sh ensaio     # nao altera nada'
Write-Host '  sudo ~/criar-banco-qas110.sh aplicar'
Write-Host '  #  ... defina as senhas com \password, como no QAS130, e depois:'
Write-Host '  sudo ~/criar-banco-qas110.sh validar'
Write-Host ''
Write-Host '  O VALIDAR DO QAS110 CONFERE O CRUZAMENTO CONTRA TRES VIZINHOS, nos dois sentidos.'
Write-Host '  Nao e zelo extra: o QAS110 compartilha a origem do SAP com os dois QAS e o CLIENT'
Write-Host '  com o DEV110, entao nenhum dos dois campos do par SAP separa esse ambiente'
Write-Host '  sozinho - o par (banco, papel) e o que sobra. Ver docs/AMBIENTE_QAS110.md.'
Write-Host ''
Write-Host '  DEPOIS DO BANCO, a tabela de login (incremento 008). O fugates_qas110 ja esta na'
Write-Host '  lista dos dois roteiros; a copia e de ESTRUTURA, entao a fugates.usuario chega la'
Write-Host '  existindo e VAZIA:'
Write-Host '    scp ../usuarios-login/aplicar-008A1.sh ../usuarios-login/aplicar-008A3.sh \'
Write-Host '        ../../docs/Incrementos/008/*.sql michael@192.168.17.40:~/'
Write-Host '    # na VM, converter CRLF e dar leitura ao postgres antes de aplicar:'
Write-Host '    sed -i "s/\r$//" ~/*.sql ~/aplicar-008A*.sh && chmod +r ~/*.sql'
Write-Host '    sudo -u postgres ~/aplicar-008A1.sh'
Write-Host '    sudo -u postgres ~/aplicar-008A3.sh'
Write-Host ''
Write-Host '  chmod +x ~/inventariar-servicos.sh ~/limpar-nginx.sh'
Write-Host '  sudo ~/inventariar-servicos.sh      # nao altera nada'
Write-Host '  sudo ~/limpar-nginx.sh conferir     # nao altera nada'
Write-Host '  sudo ~/limpar-nginx.sh aplicar'
