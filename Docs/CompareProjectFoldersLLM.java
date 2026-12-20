package org.refactoringminer.test;

import com.fasterxml.jackson.databind.ObjectMapper;
import gr.uom.java.xmi.UMLModel;
import gr.uom.java.xmi.UMLModelASTReader;
import gr.uom.java.xmi.decomposition.UMLOperationBodyMapper;
import gr.uom.java.xmi.diff.ExtractOperationRefactoring;
import gr.uom.java.xmi.diff.InlineOperationRefactoring;
import gr.uom.java.xmi.diff.MoveOperationRefactoring;
import gr.uom.java.xmi.diff.RenameOperationRefactoring;
import gr.uom.java.xmi.diff.UMLModelDiff;
import org.refactoringminer.api.Refactoring;
import org.refactoringminer.test.RefactoringPopulator.Root;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;
import java.util.stream.Stream;

/**
 * Compara os arquivos .java entre as pastas prev/ e curr/ (ou pasta gerada por LLM)
 * usando o RefactoringMiner 2.0 e verifica se as refatorações detectadas condizem
 * com o gabarito do oráculo (data.json).
 */
public class CompareProjectFoldersLLM {

    public static void main(String[] args) throws Exception {
        if (args.length < 4) {
            System.err.println("Uso: CompareProjectFoldersLLM <projectFolderName> <prevDir> <currDir> <oracleJsonPath>");
            System.exit(2);
        }

        String projectFolderName = args[0];
        File prevDir = new File(args[1]);
        File currDir = new File(args[2]);
        File oracleJsonFile = new File(args[3]);

        if (!prevDir.exists() || !prevDir.isDirectory()) {
            System.err.println("Pasta prev nao encontrada: " + prevDir.getAbsolutePath());
            System.exit(2);
        }
        if (!currDir.exists() || !currDir.isDirectory()) {
            System.err.println("Pasta curr nao encontrada: " + currDir.getAbsolutePath());
            System.exit(2);
        }

        System.out.println("=================================================================");
        System.out.println(" Verificacao de Refatoracao (RefactoringMiner 2.0)");
        System.out.println("=================================================================");
        System.out.println(" Projeto / Commit : " + projectFolderName);
        System.out.println(" Pasta prev       : " + prevDir.getAbsolutePath());
        System.out.println(" Pasta curr (LLM) : " + currDir.getAbsolutePath());

        // 1. Lê os arquivos .java e diretórios de prev e curr e constrói os modelos AST/UML
        long startTime = System.currentTimeMillis();
        Map<String, String> filesBefore = new LinkedHashMap<>();
        Set<String> dirsBefore = new LinkedHashSet<>();
        populateFolderContents(prevDir, filesBefore, dirsBefore);

        Map<String, String> filesCurrent = new LinkedHashMap<>();
        Set<String> dirsCurrent = new LinkedHashSet<>();
        populateFolderContents(currDir, filesCurrent, dirsCurrent);

        UMLModel parentModel = new UMLModelASTReader(filesBefore, dirsBefore).getUmlModel();
        UMLModel currentModel = new UMLModelASTReader(filesCurrent, dirsCurrent).getUmlModel();
        UMLModelDiff modelDiff = parentModel.diff(currentModel);
        List<Refactoring> detectedRefactorings = modelDiff.getRefactorings();
        long elapsedMs = System.currentTimeMillis() - startTime;

        System.out.println(" Tempo de analise : " + elapsedMs + " ms");
        System.out.println(" Classes em prev  : " + parentModel.getClassList().size() + " (" + filesBefore.size() + " arquivos .java)");
        System.out.println(" Classes em curr  : " + currentModel.getClassList().size() + " (" + filesCurrent.size() + " arquivos .java)");
        System.out.println("-----------------------------------------------------------------");

        Set<String> detectedNormalized = new LinkedHashSet<>();
        for (Refactoring ref : detectedRefactorings) {
            detectedNormalized.addAll(normalize(ref.toString()));
        }

        System.out.println("\n[1] REFATORACOES DETECTADAS ENTRE prev/ E curr/ (" + detectedNormalized.size() + "):");
        if (detectedRefactorings.isEmpty()) {
            System.out.println("  (Nenhuma refatoracao detectada)");
        } else {
            for (Refactoring ref : detectedRefactorings) {
                System.out.println("  * [" + ref.getName() + "] " + normalizeSingle(ref.toString()));
                printBodyMapperSummary(ref);
            }
        }

        // 2. Carrega o oráculo (data.json) para comparar com o gabarito do commit
        if (!oracleJsonFile.exists()) {
            System.out.println("\nArquivo data.json nao encontrado em: " + oracleJsonFile.getAbsolutePath());
            return;
        }

        String[] parts = projectFolderName.split("-");
        String shaPrefix = parts[parts.length - 1];
        String repoPrefix = projectFolderName.substring(0, projectFolderName.length() - shaPrefix.length() - 1);

        ObjectMapper mapper = new ObjectMapper();
        List<Root> roots = mapper.readValue(oracleJsonFile,
                mapper.getTypeFactory().constructCollectionType(List.class, Root.class));

        Root matchedCommit = null;
        for (Root r : roots) {
            if (r.sha1 != null && r.sha1.startsWith(shaPrefix)
                    && r.repository != null && r.repository.toLowerCase().contains(repoPrefix.toLowerCase())) {
                matchedCommit = r;
                break;
            }
        }
        if (matchedCommit == null) {
            for (Root r : roots) {
                if (r.sha1 != null && r.sha1.startsWith(shaPrefix)) {
                    matchedCommit = r;
                    break;
                }
            }
        }

        if (matchedCommit == null) {
            System.out.println("\nCommit com prefixo " + shaPrefix + " nao encontrado no data.json.");
            return;
        }

        Set<String> expectedTPs = new LinkedHashSet<>();
        Set<String> knownFPs = new LinkedHashSet<>();
        for (RefactoringPopulator.Refactoring oracleRef : matchedCommit.refactorings) {
            if (oracleRef.validation != null && oracleRef.validation.contains("TP")) {
                expectedTPs.addAll(normalize(oracleRef.description));
            } else if (oracleRef.validation != null && oracleRef.validation.equals("FP")) {
                knownFPs.addAll(normalize(oracleRef.description));
            }
        }

        // 3. Calcula interseção (TP), faltantes (FN) e extras (Adicionais/FP)
        Set<String> matchedTPs = new LinkedHashSet<>();
        Set<String> missingFNs = new LinkedHashSet<>();
        for (String exp : expectedTPs) {
            if (detectedNormalized.contains(exp)) {
                matchedTPs.add(exp);
            } else {
                missingFNs.add(exp);
            }
        }

        Set<String> extraDetected = new LinkedHashSet<>(detectedNormalized);
        extraDetected.removeAll(expectedTPs);

        System.out.println("\n[2] COMPARACAO COM O ORACULO (Commit " + matchedCommit.sha1 + "):");
        System.out.println("  Esperadas no Oraculo (TP) : " + expectedTPs.size());
        System.out.println("  Confirmadas em curr (TP)  : " + matchedTPs.size());
        System.out.println("  Nao encontradas (FN)      : " + missingFNs.size());
        System.out.println("  Extras / Divergentes      : " + extraDetected.size());

        if (!matchedTPs.isEmpty()) {
            System.out.println("\n  [OK] Refatoracoes que CONDIZEM exatamente com o Oraculo (" + matchedTPs.size() + "):");
            for (String tp : matchedTPs) {
                System.out.println("    + " + tp);
            }
        }

        if (!missingFNs.isEmpty()) {
            System.out.println("\n  [!] Refatoracoes esperadas no Oraculo mas NAO detectadas (FN = " + missingFNs.size() + "):");
            for (String fn : missingFNs) {
                System.out.println("    - " + fn);
            }
        }

        if (!extraDetected.isEmpty()) {
            System.out.println("\n  [?] Refatoracoes extras/diferentes realizadas em curr (" + extraDetected.size() + "):");
            for (String extra : extraDetected) {
                String tag = knownFPs.contains(extra) ? " [Marcada como FP no Oraculo]" : " [Nova / Divergente]";
                System.out.println("    ~ " + extra + tag);
            }
        }

        double precision = detectedNormalized.isEmpty() ? 1.0 : (double) matchedTPs.size() / detectedNormalized.size();
        double recall = expectedTPs.isEmpty() ? 1.0 : (double) matchedTPs.size() / expectedTPs.size();

        System.out.println("\n=================================================================");
        System.out.printf(" METRICAS DE CONFORMIDADE: Precisao = %.1f%% (%d/%d) | Recall = %.1f%% (%d/%d)%n",
                precision * 100.0, matchedTPs.size(), detectedNormalized.size(),
                recall * 100.0, matchedTPs.size(), expectedTPs.size());
        if (missingFNs.isEmpty() && !matchedTPs.isEmpty()) {
            System.out.println(" RESULTADO: TODAS as refatoracoes esperadas no oraculo foram preservadas!");
            System.out.println("=================================================================");
            System.exit(0);
        } else {
            System.out.println(" RESULTADO: Ha divergencias em relacao ao gabarito do oraculo.");
            System.out.println("=================================================================");
            System.exit(1);
        }
    }

    private static void populateFolderContents(File rootFolder, Map<String, String> fileContents, Set<String> repositoryDirectories) throws IOException {
        Path rootPath = rootFolder.toPath().toAbsolutePath().normalize();
        try (Stream<Path> walk = Files.walk(rootPath)) {
            List<Path> javaFiles = walk
                    .filter(Files::isRegularFile)
                    .filter(p -> p.toString().endsWith(".java"))
                    .collect(Collectors.toList());

            for (Path javaFile : javaFiles) {
                String relPath = rootPath.relativize(javaFile.toAbsolutePath().normalize()).toString().replace('\\', '/');
                String content = new String(Files.readAllBytes(javaFile), StandardCharsets.UTF_8);
                fileContents.put(relPath, content);

                if (relPath.contains("/")) {
                    String directory = relPath.substring(0, relPath.lastIndexOf("/"));
                    repositoryDirectories.add(directory);
                    String subDir = directory;
                    while (subDir.contains("/")) {
                        subDir = subDir.substring(0, subDir.lastIndexOf("/"));
                        repositoryDirectories.add(subDir);
                    }
                }
            }
        }
    }

    private static void printBodyMapperSummary(Refactoring ref) {
        UMLOperationBodyMapper mapper = null;
        if (ref instanceof ExtractOperationRefactoring) {
            mapper = ((ExtractOperationRefactoring) ref).getBodyMapper();
        } else if (ref instanceof InlineOperationRefactoring) {
            mapper = ((InlineOperationRefactoring) ref).getBodyMapper();
        } else if (ref instanceof RenameOperationRefactoring) {
            mapper = ((RenameOperationRefactoring) ref).getBodyMapper();
        } else if (ref instanceof MoveOperationRefactoring) {
            mapper = ((MoveOperationRefactoring) ref).getBodyMapper();
        }
        if (mapper != null) {
            int mapped = mapper.getMappings().size();
            int unmappedT1 = mapper.getNonMappedLeavesT1().size();
            int unmappedT2 = mapper.getNonMappedLeavesT2().size();
            System.out.printf("      -> Mapeamento de instrucoes: %d casadas | %d nao mapeadas em prev | %d nao mapeadas em curr%n",
                    mapped, unmappedT1, unmappedT2);
        }
    }

    private static List<String> normalize(String refactoring) {
        refactoring = normalizeSingle(refactoring);
        int begin = refactoring.indexOf("from classes [");
        if (begin != -1) {
            int end = refactoring.lastIndexOf(']');
            String types = refactoring.substring(begin + "from classes [".length(), end);
            String[] typesArray = types.split(", ");
            List<String> refactorings = new ArrayList<>();
            for (String type : typesArray) {
                refactorings.add(refactoring.substring(0, begin) + "from class " + type);
            }
            return refactorings;
        }
        return Collections.singletonList(refactoring);
    }

    private static String normalizeSingle(String refactoring) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < refactoring.length(); i++) {
            char c = refactoring.charAt(i);
            if (c == '\t') {
                c = ' ';
            }
            sb.append(c);
        }
        return sb.toString();
    }
}
