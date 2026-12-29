# Restaurant Review na Google Cloud

Deploy de uma aplicação **FastAPI + PostgreSQL** na Google Cloud, com infraestrutura em código, pipeline de CI/CD, monitoramento e alertas. Projeto feito para um desafio técnico de SRE / DevOps.

**Aplicação no ar:** <https://restaurant-app-t4ju7lxtsq-rj.a.run.app>

O código da aplicação vem do exemplo [Azure-Samples/msdocs-fastapi-postgresql-sample-app](https://github.com/Azure-Samples/msdocs-fastapi-postgresql-sample-app). O que foi feito aqui está em [O que mudou em relação ao original](#o-que-mudou-em-relação-ao-original).

## Arquitetura

```mermaid
flowchart LR
    user([Usuário]) -->|HTTPS| run

    subgraph gcp["Google Cloud · southamerica-east1"]
        run["Cloud Run<br/>FastAPI · 0 a 2 instâncias"]
        subgraph vpc["VPC privada"]
            sql[("Cloud SQL<br/>PostgreSQL 16<br/>sem IP público")]
        end
        secrets["Secret Manager"]
        registry["Artifact Registry"]
        monitoring["Cloud Monitoring<br/>uptime check + 3 alertas"]
    end

    run -->|"IP privado + TLS"| sql
    secrets -->|"senha do banco e token"| run
    registry -->|imagem| run
    monitoring -->|"testa a cada minuto"| run
    monitoring -->|alerta| email([E-mail])
    run -->|"métricas e traces (OpenTelemetry)"| grafana["Grafana Cloud"]
    github["GitHub Actions"] -->|"push da imagem, sem chave (WIF)"| registry
    github -->|deploy| run
```

A URL da aplicação é o único ponto de entrada público. O banco só responde dentro da rede privada.

## Decisões técnicas

### Serviços e tecnologias

| Escolha | Por quê | Alternativa descartada |
|---|---|---|
| **Cloud Run** | A aplicação é um único container sem estado. HTTPS, escala e rollback já vêm prontos. | GKE: complexidade demais para um serviço. VM: exigiria cuidar de sistema, patches e HTTPS. |
| **Cloud SQL** | Backup, atualizações e recuperação ficam com o Google. | PostgreSQL em container ou VM: mais barato, mas a operação seria toda manual. |
| **Terraform** | A infraestrutura é revisável e pode ser repetida em outro projeto. | Criar pelo console: não deixa histórico nem dá para repetir igual. |
| **GitHub Actions** | Fica junto do código e entra na GCP sem chave salva. | Cloud Build: também atenderia. |
| **OpenTelemetry + Grafana Cloud** | O OpenTelemetry é um padrão aberto, então dá para trocar de ferramenta sem mudar o código. | Só Cloud Monitoring: continua em uso para uptime e alertas. |

### Disponibilidade e escalabilidade

- O Cloud Run escala de 0 a 2 instâncias, com até 40 requisições simultâneas em cada uma.
- Uma revisão nova só recebe tráfego depois que a página inicial, que consulta o banco, responde.
- O teto de 2 instâncias, com 2 processos cada, protege o banco, que aceita poucas conexões, e limita o gasto.
- **O banco é o ponto único de falha.** Ele fica em uma única zona, por custo. O que protege os dados é o backup diário e a recuperação para um ponto no tempo (7 dias).

### Segurança

- **Banco:** sem IP público e só aceita conexões criptografadas.
- **Segredos:** a senha do banco é gerada pelo Terraform e fica no Secret Manager, junto com o token do Grafana. Nenhum dos dois está no Git.
- **Deploy sem chave:** o GitHub usa credenciais temporárias (Workload Identity Federation), aceitas só deste repositório e da branch `main`.
- **Menor privilégio:** a aplicação e o pipeline têm contas separadas, cada uma só com as permissões de que precisa.
- **Container:** imagem em dois estágios, sem compilador e sem `pip`, com usuário sem privilégios.
- **Verificação automática:** o Trivy analisa código, segredos, Terraform e imagem. Falhas HIGH ou CRITICAL bloqueiam o pipeline (na imagem, as que já têm correção).

### Custos

Estimativa com tudo ligado 24 horas por dia, a preços de lista aproximados:

| Serviço | Por mês |
|---|---|
| Cloud Run (1 vCPU, 512 MB, CPU sempre disponível) | US$ 40 a 60 |
| Cloud SQL (`db-f1-micro`, 10 GB) | US$ 12 a 15 |
| Demais serviços | Perto de zero, dentro das cotas gratuitas |
| **Total** | **US$ 55 a 75** |

A decisão que mais pesa é manter a **CPU sempre disponível** (`cpu_idle = false`). A telemetria é enviada em segundo plano e, sem CPU, pode atrasar ou se perder. Trocar essa linha levaria o total para perto de US$ 15 por mês, com métricas menos confiáveis.

### Manutenção e operação

- O **Terraform** cuida da infraestrutura e o **pipeline** cuida de qual imagem está no ar.
- Cada imagem tem como tag o hash do commit: dá para saber que código está em cada revisão.
- O rollback é um comando e não exige gerar a imagem de novo.

## Monitoramento e observabilidade

| Pergunta | Onde ver |
|---|---|
| Está no ar? | Uptime check a cada minuto, de várias regiões |
| Está falhando ou lenta? | Dashboard no Grafana: requisições, erros e latência (método RED) |
| Em que parte está lenta? | Traces no Grafana, da requisição até a consulta SQL |
| O que aconteceu? | Cloud Logging |

Três alertas chegam por e-mail, cada um com um passo a passo de investigação:

| Alerta | Quando dispara |
|---|---|
| Aplicação fora do ar | Uptime check falha em mais de uma região por 2 minutos |
| Erros acima do normal | Mais de 10 respostas 5xx em 5 minutos |
| CPU do banco alta | Acima de 80% por 5 minutos |

**Teste realizado em 29/12/2026:** 40 erros provocados de propósito geraram o incidente e o e-mail em cerca de 4 minutos. O incidente se encerrou sozinho 5 minutos depois.

O dashboard está versionado em [`grafana/dashboard-restaurant-app.json`](grafana/dashboard-restaurant-app.json).

## CI/CD

Definido em [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml).

| Etapa | Pull Request | `main` |
|---|:---:|:---:|
| 1. Trivy: código, segredos, Dockerfile e Terraform | ✅ | ✅ |
| 2. Build da imagem | ✅ | ✅ |
| 3. Trivy: imagem | ✅ | ✅ |
| 4. Teste da aplicação com um PostgreSQL real | ✅ | ✅ |
| 5. Login na GCP sem chave | | ✅ |
| 6. Envio da imagem | | ✅ |
| 7. Deploy no Cloud Run | | ✅ |
| 8. Verificação da URL pública | | ✅ |

## Rodar localmente

Requer Docker. Sobe a aplicação, o PostgreSQL e um Grafana local:

```bash
docker compose up --build
```

- Aplicação: <http://localhost:8000>
- Grafana: <http://localhost:3000> (usuário `admin`, senha `admin`)

Com o ambiente no ar, o teste das funções principais roda em outro terminal. Ele cria dados de teste, então use só localmente:

```bash
scripts/smoke-test.sh
```

## Publicar em outro projeto da GCP

Requer `gcloud`, Terraform 1.11 ou superior, um projeto com faturamento ativo, um fork deste repositório e uma conta no Grafana Cloud. Troque `SEU_PROJETO` pelo ID do projeto.

1. Prepare o projeto e o bucket que guarda o estado do Terraform:

   ```bash
   gcloud config set project SEU_PROJETO
   gcloud auth application-default login
   gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com
   gcloud storage buckets create gs://SEU_PROJETO-tfstate --location=southamerica-east1 --uniform-bucket-level-access --public-access-prevention
   gcloud storage buckets update gs://SEU_PROJETO-tfstate --versioning
   ```

2. Copie o arquivo de variáveis e preencha os valores. O `terraform.tfvars` não vai para o Git:

   ```bash
   cd terraform
   cp terraform.tfvars.example terraform.tfvars
   ```

3. Crie a infraestrutura:

   ```bash
   terraform init -backend-config="bucket=SEU_PROJETO-tfstate"
   terraform plan -out=tfplan
   terraform apply tfplan
   ```

   Até o primeiro deploy, a URL mostra uma página de exemplo do Google.

4. No fork, abra a aba **Actions** e ative os workflows. Depois, em **Settings → Secrets and variables → Actions → Variables**, crie:

   | Variável | Valor |
   |---|---|
   | `GCP_PROJECT_ID` | ID do projeto |
   | `GCP_REGION` | `southamerica-east1` |
   | `APP_NAME` | `restaurant-app` |
   | `WIF_PROVIDER` | Saída `github_workload_identity_provider` do Terraform |
   | `DEPLOYER_SA` | Saída `github_deployer_service_account` do Terraform |

5. Faça o merge de um Pull Request na `main`. O pipeline publica a aplicação.

6. No Grafana Cloud, importe o dashboard e escolha a fonte de dados que termina em `-prom`.

## Operação

Listar as revisões:

```bash
gcloud run revisions list --service restaurant-app --region southamerica-east1
```

Voltar para uma revisão anterior:

```bash
gcloud run services update-traffic restaurant-app --region southamerica-east1 --to-revisions=NOME_DA_REVISAO=100
```

Voltar a usar sempre a revisão mais nova. Sem este passo, os próximos deploys não recebem tráfego:

```bash
gcloud run services update-traffic restaurant-app --region southamerica-east1 --to-latest
```

Remover a infraestrutura, **incluindo os dados do banco** (na pasta `terraform`):

```bash
terraform destroy
```

## Limitações conhecidas e próximos passos

| Hoje | Em produção |
|---|---|
| Banco em uma zona e na menor máquina | `availability_type = "REGIONAL"`, com réplica em outra zona, e máquina maior |
| `/details/{id}` de um restaurante inexistente responde 500 (comportamento do código original, usado para testar o alerta) | Responder 404 |
| Tabelas criadas na inicialização da aplicação | Migrações versionadas, em uma etapa própria do deploy |
| Sem domínio próprio nem WAF | Load Balancer com Cloud Armor na frente do Cloud Run |
| Merge na `main` possível sem esperar o pipeline | Proteção da branch, exigindo os testes |
| Aplicação sem login | Autenticação para criar e avaliar |

## Um problema encontrado no caminho

O dashboard chegou a mostrar cerca de 10 requisições por segundo, enquanto os logs do Cloud Run registravam 6 por minuto. O pico só existia quando havia duas instâncias no ar.

A causa era o identificador de cada processo nas métricas, formado pelo nome da máquina e pelo número do processo. Ele se repetia entre as instâncias, e o Grafana lia duas contagens misturadas como reinícios do contador. Reproduzido localmente, 2 requisições por segundo apareciam como 9,9. Com um identificador único por processo, passaram a aparecer como 2,0.

## O que mudou em relação ao original

- **Novo:** `Dockerfile`, `docker-compose.yml`, `terraform/`, `grafana/`, `scripts/`, pipeline e telemetria (`src/fastapi_app/telemetry.py`).
- **Removido:** infraestrutura e workflows do Azure, e o envio de dados ao Azure Monitor.
- **Ajustado:** versões das bibliotecas, nome e ícone na interface e trechos incompatíveis com as versões novas. As funcionalidades são as mesmas.

## Licença

[MIT](LICENSE). Aplicação original © Microsoft Corporation.
