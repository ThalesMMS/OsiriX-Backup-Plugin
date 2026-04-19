const fs = require('fs');
const path = require('path');

// --- Configuration ---
const projectRoot = path.resolve(__dirname, '..');
const outputFileName = 'all_project_code.txt';
const filesToInclude = [
    path.join('Sources', 'Swift', 'Core', 'Plugin.swift'),
    path.join('Sources', 'Swift', 'OsiriXBackupController.swift'),
    path.join('Sources', 'Swift', 'Core', 'OsiriXBackup.swift'),
    path.join('Resources', 'Info.plist'),
    path.join('Resources', 'Settings.xib') // Note: This is an XML file that defines the UI.
];
// --- End of Configuration ---

const outputFilePath = path.join(projectRoot, outputFileName);
let allContent = [];

console.log('Starting code file collection...');

filesToInclude.forEach(fileName => {
    const filePath = path.join(projectRoot, fileName);
    try {
        if (fs.existsSync(filePath)) {
            console.log(`Reading file: ${fileName}`);
            const content = fs.readFileSync(filePath, 'utf8');
            allContent.push(`// --- File: ${fileName} ---`);
            allContent.push(content);
            allContent.push(`// --- End of file: ${fileName} ---\n\n`);
        } else {
            console.warn(`WARNING: File not found and will be skipped: ${fileName}`);
            allContent.push(`// --- File: ${fileName} (NOT FOUND) ---\n\n`);
        }
    } catch (error) {
        console.error(`ERROR reading file ${fileName}: ${error.message}`);
        allContent.push(`// --- File: ${fileName} (ERROR READING) ---\n\nError: ${error.message}\n\n`);
    }
});

try {
    fs.writeFileSync(outputFilePath, allContent.join('\n'));
    console.log(`\nSuccess! File contents were saved to: ${outputFilePath}`);
} catch (error) {
    console.error(`ERROR writing output file ${outputFileName}: ${error.message}`);
}
